import Foundation
import Testing
@testable import GitMobile

/// Records what the relay client sends instead of touching the network.
private nonisolated final class RelayStubURLProtocol: URLProtocol, @unchecked Sendable {
    struct Sent {
        let method: String
        let path: String
        let body: Data?
        let installID: String?
    }

    nonisolated(unsafe) private static var sent: [Sent] = []
    nonisolated(unsafe) private static var registerStatus = 200
    private static let lock = NSLock()

    static let hookURL =
        "https://relay.example.com/v1/hooks/install-1/hook-token-1"

    static func reset(registerStatus: Int = 200) {
        lock.withLock {
            sent = []
            Self.registerStatus = registerStatus
        }
    }

    static var requests: [Sent] {
        lock.withLock { sent }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(
        for request: URLRequest
    ) -> URLRequest {
        request
    }

    override func startLoading() {
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                guard count > 0 else { break }
                data.append(buffer, count: count)
            }
            stream.close()
            body = data
        }
        Self.lock.withLock {
            Self.sent.append(
                Sent(
                    method: request.httpMethod ?? "",
                    path: request.url?.path ?? "",
                    body: body,
                    installID: request.value(
                        forHTTPHeaderField: "X-Install-Id"
                    )
                )
            )
        }
        let isRegister =
            request.httpMethod == "POST"
            && request.url?.path == "/v1/live-activities"
        let status =
            isRegister ? Self.lock.withLock { Self.registerStatus } : 204
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: nil,
                headerFields: nil
            )!,
            cacheStoragePolicy: .notAllowed
        )
        if isRegister, status == 200 {
            client?.urlProtocol(
                self,
                didLoad: Data(#"{"hookURL":"\#(Self.hookURL)"}"#.utf8)
            )
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// Records the hook calls instead of talking to a Git host.
private nonisolated final class FakeWebhookService:
    PipelineWebhookManaging,
    @unchecked Sendable
{
    enum Call: Equatable {
        case ensure(project: String, hookURL: String, secret: String)
        case remove(project: String, hookID: String)
    }

    let scope = "https://git.example.com"
    private let lock = NSLock()
    private var recorded: [Call] = []
    private var counter = 0
    private let failEnsure: Bool

    init(failEnsure: Bool = false) {
        self.failEnsure = failEnsure
    }

    var calls: [Call] {
        lock.withLock { recorded }
    }

    func ensureHook(
        for target: RelayLiveActivityRegistration.Target,
        hookURL: URL,
        secret: String
    ) async throws -> String {
        // Slow enough for concurrent trackers to overlap.
        try? await Task.sleep(for: .milliseconds(20))
        return try lock.withLock {
            recorded.append(
                .ensure(
                    project: target.projectIdentifier,
                    hookURL: hookURL.absoluteString,
                    secret: secret
                )
            )
            if failEnsure {
                throw ProviderError.api(.forbidden)
            }
            counter += 1
            return "hook-\(counter)"
        }
    }

    func removeHook(
        for target: RelayLiveActivityRegistration.Target,
        hookID: String
    ) async throws {
        lock.withLock {
            recorded.append(
                .remove(project: target.projectIdentifier, hookID: hookID)
            )
        }
    }
}

/// Collects `RelayLog` lines for the duration of one test. The sink
/// closure captures only the storage, never the capture itself, so a
/// replaced sink cannot trigger this object's deinit under the lock.
private nonisolated final class LogCapture: @unchecked Sendable {
    private final class Storage: @unchecked Sendable {
        let lock = NSLock()
        var lines: [String] = []
    }

    private let storage = Storage()

    init() {
        let storage = storage
        RelayLog.setSink(owner: self) { line in
            storage.lock.withLock { storage.lines.append(line) }
        }
    }

    deinit {
        RelayLog.clearSink(owner: self)
    }

    var text: String {
        storage.lock.withLock { storage.lines.joined(separator: "\n") }
    }
}

@Suite("Relay registration lifecycle", .serialized)
@MainActor
struct PipelineActivityRelayCoordinatorTests {
    private let identity = RelayInstallIdentity(
        installID: UUID(),
        secret: "secret"
    )

    private func makeRegistry() -> PipelineWebhookRegistry {
        PipelineWebhookRegistry(
            defaults: UserDefaults(suiteName: UUID().uuidString)!
        )
    }

    private func makeCoordinator(
        registerStatus: Int = 200,
        webhooks: PipelineWebhookRegistry? = nil
    ) -> PipelineActivityRelayCoordinator {
        RelayStubURLProtocol.reset(registerStatus: registerStatus)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RelayStubURLProtocol.self]
        let identity = identity
        return PipelineActivityRelayCoordinator(
            client: RelayClient(
                baseURL: URL(string: "https://relay.example.com")!,
                session: URLSession(configuration: configuration),
                identityProvider: { identity }
            ),
            environment: RelayEnvironment(rawValue: "sandbox")!,
            webhooks: webhooks ?? makeRegistry()
        )
    }

    private func handle(
        id: String = "activity-1"
    ) -> (PipelineActivityHandle, AsyncStream<Data>.Continuation) {
        let (stream, continuation) = AsyncStream<Data>.makeStream()
        return (
            PipelineActivityHandle(
                id: id,
                attributes: PipelineActivityAttributes(
                    projectPath: "acme/web",
                    ref: "main",
                    pipelineNumber: 7,
                    webURL: URL(string: "https://gitlab.example.com/p/1")
                ),
                pushTokens: stream
            ),
            continuation
        )
    }

    private func descriptor(
        delay: Duration = .zero,
        pipelineID: Int = 2,
        webhooks: (any PipelineWebhookManaging)? = nil
    ) -> PipelineActivityRelayDescriptor {
        PipelineActivityRelayDescriptor(
            makeTarget: {
                try? await Task.sleep(for: delay)
                return .gitlab(projectID: 1, pipelineID: pipelineID)
            },
            webhooks: webhooks
        )
    }

    private func waitForRequests(count: Int) async {
        for _ in 0..<200 where RelayStubURLProtocol.requests.count < count {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private func waitForCalls(
        _ service: FakeWebhookService,
        count: Int
    ) async {
        for _ in 0..<300 where service.calls.count < count {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("A push token registers the pipeline without any Git credential")
    func tokenRegisters() async throws {
        let coordinator = makeCoordinator()
        let (activity, tokens) = handle()
        coordinator.observe(activity, descriptor: descriptor())

        tokens.yield(Data([0xAB, 0xCD]))
        await waitForRequests(count: 1)

        let request = try #require(RelayStubURLProtocol.requests.first)
        #expect(request.method == "POST")
        #expect(request.path == "/v1/live-activities")
        #expect(request.installID == identity.installID.uuidString)
        let bodyData = try #require(request.body)
        let body = try #require(
            JSONSerialization.jsonObject(with: bodyData)
                as? [String: Any]
        )
        #expect(body["activityId"] as? String == "activity-1")
        #expect(body["pushToken"] as? String == "abcd")
        #expect(body["environment"] as? String == "sandbox")
        #expect(body["provider"] as? String == "gitlab")
        #expect(body["accessToken"] == nil)
        #expect(body["apiBaseURL"] == nil)
        let target = body["target"] as? [String: [String: Int]]
        #expect(target == ["gitlab": ["projectID": 1, "pipelineID": 2]])
        let attributes = body["attributes"] as? [String: Any]
        #expect(attributes?["projectPath"] as? String == "acme/web")
        #expect(attributes?["pipelineNumber"] as? Int == 7)
    }

    @Test("The relay's hookURL drives the webhook, its last path part is the secret")
    func hookURLEnsuresWebhook() async {
        let service = FakeWebhookService()
        let coordinator = makeCoordinator()
        let (activity, tokens) = handle()
        coordinator.observe(
            activity,
            descriptor: descriptor(webhooks: service)
        )

        tokens.yield(Data([0x01]))
        await waitForCalls(service, count: 1)

        #expect(
            service.calls == [
                .ensure(
                    project: "gitlab:1",
                    hookURL: RelayStubURLProtocol.hookURL,
                    secret: "hook-token-1"
                )
            ]
        )
    }

    @Test("Two pipelines of one project share a hook; the last stop removes it")
    func sharedHookRemovedWithLastTracker() async {
        let service = FakeWebhookService()
        let coordinator = makeCoordinator()
        let (first, firstTokens) = handle(id: "a")
        let (second, secondTokens) = handle(id: "b")
        coordinator.observe(
            first,
            descriptor: descriptor(pipelineID: 2, webhooks: service)
        )
        coordinator.observe(
            second,
            descriptor: descriptor(pipelineID: 3, webhooks: service)
        )

        firstTokens.yield(Data([0x01]))
        secondTokens.yield(Data([0x02]))
        await waitForRequests(count: 2)
        try? await Task.sleep(for: .milliseconds(150))
        #expect(service.calls.count == 1)

        coordinator.stop(activityID: "a")
        try? await Task.sleep(for: .milliseconds(100))
        #expect(service.calls.count == 1)

        coordinator.stop(activityID: "b")
        await waitForCalls(service, count: 2)
        #expect(
            service.calls.last == .remove(project: "gitlab:1", hookID: "hook-1")
        )
    }

    @Test("A failing webhook is silent and leaves nothing to remove")
    func webhookFailureIsSilent() async {
        let service = FakeWebhookService(failEnsure: true)
        let coordinator = makeCoordinator()
        let (activity, tokens) = handle()
        coordinator.observe(
            activity,
            descriptor: descriptor(webhooks: service)
        )

        tokens.yield(Data([0x01]))
        await waitForCalls(service, count: 1)
        try? await Task.sleep(for: .milliseconds(50))
        coordinator.stop(activityID: "activity-1")
        try? await Task.sleep(for: .milliseconds(100))

        #expect(service.calls.count == 1)
        #expect(
            RelayStubURLProtocol.requests.contains { $0.method == "DELETE" }
        )
    }

    @Test("No hookURL from the relay means no webhook")
    func rejectedRegistrationCreatesNoWebhook() async {
        let service = FakeWebhookService()
        let coordinator = makeCoordinator(registerStatus: 500)
        let (activity, tokens) = handle()
        coordinator.observe(
            activity,
            descriptor: descriptor(webhooks: service)
        )

        tokens.yield(Data([0x01]))
        await waitForRequests(count: 1)
        try? await Task.sleep(for: .milliseconds(100))

        #expect(service.calls.isEmpty)
    }

    @Test("Stopping while the target resolves leaves no relay row or hook")
    func stopBeforeRegistrationCompletes() async {
        let service = FakeWebhookService()
        let coordinator = makeCoordinator()
        let (activity, tokens) = handle()
        coordinator.observe(
            activity,
            descriptor: descriptor(
                delay: .milliseconds(150),
                webhooks: service
            )
        )

        tokens.yield(Data([0x01]))
        try? await Task.sleep(for: .milliseconds(30))
        coordinator.stop(activityID: "activity-1")
        try? await Task.sleep(for: .milliseconds(350))

        let sent = RelayStubURLProtocol.requests
        #expect(sent.filter { $0.method == "POST" }.isEmpty)
        #expect(
            sent.contains {
                $0.method == "DELETE"
                    && $0.path == "/v1/live-activities/activity-1"
            }
        )
        #expect(service.calls.isEmpty)
    }

    @Test("Stopping while the hook is being created removes it afterwards")
    func stopDuringEnsureRemovesHook() async {
        let service = FakeWebhookService()
        let coordinator = makeCoordinator()
        let (activity, tokens) = handle()
        coordinator.observe(
            activity,
            descriptor: descriptor(webhooks: service)
        )

        tokens.yield(Data([0x01]))
        await waitForRequests(count: 1)
        try? await Task.sleep(for: .milliseconds(5))
        coordinator.stop(activityID: "activity-1")
        await waitForCalls(service, count: 2)

        #expect(
            service.calls == [
                .ensure(
                    project: "gitlab:1",
                    hookURL: RelayStubURLProtocol.hookURL,
                    secret: "hook-token-1"
                ),
                .remove(project: "gitlab:1", hookID: "hook-1"),
            ]
        )
    }

    @Test("A repeated identical token is not re-registered")
    func repeatedTokenRegistersOnce() async {
        let coordinator = makeCoordinator()
        let (activity, tokens) = handle()
        coordinator.observe(activity, descriptor: descriptor())

        tokens.yield(Data([0x02]))
        tokens.yield(Data([0x02]))
        await waitForRequests(count: 1)
        try? await Task.sleep(for: .milliseconds(100))

        #expect(RelayStubURLProtocol.requests.count == 1)
    }

    @Test("A rejected registration says why, and leaks no secret into the log")
    func rejectedRegistrationIsLoggedWithoutSecrets() async {
        let log = LogCapture()
        let coordinator = makeCoordinator(registerStatus: 500)
        let (activity, tokens) = handle()
        coordinator.observe(
            activity,
            descriptor: descriptor(webhooks: FakeWebhookService())
        )

        tokens.yield(Data([0xAB, 0xCD]))
        await waitForRequests(count: 1)
        try? await Task.sleep(for: .milliseconds(100))

        #expect(log.text.contains("relay register failed: http(500) hookURL=no"))
        #expect(log.text.contains("push token received length=4"))
        #expect(!log.text.contains("abcd"))
        #expect(!log.text.contains("secret"))
        #expect(!log.text.contains("Bearer"))
        #expect(!log.text.contains(identity.installID.uuidString))
    }

    @Test("A failing webhook is logged by reason without the hook token")
    func webhookFailureIsLoggedWithoutSecrets() async {
        let log = LogCapture()
        let service = FakeWebhookService(failEnsure: true)
        let coordinator = makeCoordinator()
        let (activity, tokens) = handle()
        coordinator.observe(
            activity,
            descriptor: descriptor(webhooks: service)
        )

        tokens.yield(Data([0x01]))
        await waitForCalls(service, count: 1)
        try? await Task.sleep(for: .milliseconds(100))

        #expect(log.text.contains("relay register ok env=sandbox hookURL=yes"))
        #expect(log.text.contains("webhook ensure failed gitlab:1: forbidden(403)"))
        #expect(log.text.contains("webhook NOT in place"))
        #expect(!log.text.contains("hook-token-1"))
        #expect(!log.text.contains("/v1/hooks/"))
    }

    @Test("Client failures are told apart: HTTP status, network, identity")
    func clientReportsFailureReason() async {
        let registration = RelayLiveActivityRegistration(
            activityID: "a",
            pushToken: "ab",
            environment: "sandbox",
            target: .gitlab(projectID: 1, pipelineID: 2),
            attributes: RelayActivityAttributes(
                PipelineActivityAttributes(
                    projectPath: "p",
                    ref: "main",
                    pipelineNumber: 1,
                    webURL: nil
                )
            )
        )
        RelayStubURLProtocol.reset(registerStatus: 403)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RelayStubURLProtocol.self]
        let identity = identity
        let denied = RelayClient(
            baseURL: URL(string: "https://relay.example.com")!,
            session: URLSession(configuration: configuration),
            identityProvider: { identity }
        )
        let noIdentity = RelayClient(
            baseURL: URL(string: "https://relay.example.com")!,
            session: URLSession(configuration: configuration),
            identityProvider: { throw RelayKeychainError(status: -1) }
        )

        #expect(
            await denied.registerReportingFailure(registration)
                == .failure(.http(statusCode: 403))
        )
        #expect(await denied.register(registration) == nil)
        #expect(
            await noIdentity.registerReportingFailure(registration)
                == .failure(.identityUnavailable)
        )
    }

    @Test("A hook recorded for an old relay URL is removed before the new one is created")
    func staleRecordedHookIsReplaced() async {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let service = FakeWebhookService()
        let target = RelayLiveActivityRegistration.Target.gitlab(
            projectID: 1,
            pipelineID: 2
        )
        let old = URL(string: "https://relay.example.com/v1/hooks/old/tok-old")!
        let new = URL(string: "https://relay.example.com/v1/hooks/new/tok-new")!

        let first = PipelineWebhookRegistry(defaults: defaults)
        #expect(
            await first.track(
                activityID: "a",
                target: target,
                service: service,
                hookURL: old
            )
        )

        // A relaunch with a reset install identity.
        let second = PipelineWebhookRegistry(defaults: defaults)
        #expect(
            await second.track(
                activityID: "b",
                target: target,
                service: service,
                hookURL: new
            )
        )

        #expect(
            service.calls == [
                .ensure(project: "gitlab:1", hookURL: old.absoluteString, secret: "tok-old"),
                .remove(project: "gitlab:1", hookID: "hook-1"),
                .ensure(project: "gitlab:1", hookURL: new.absoluteString, secret: "tok-new"),
            ]
        )
    }
}

/// The Git host side: what the GitLab / GitHub services send.
@Suite("Relay webhook services")
struct PipelineWebhookServiceTests {
    private nonisolated static let hookURL = URL(
        string: "https://relay.example.com/v1/hooks/install-1/hook-token-1"
    )!

    @Test("Failure descriptions name the status and carry no response text")
    func logDescriptionsAreShort() {
        #expect(RelayLog.describe(ProviderError.api(.forbidden)) == "forbidden(403)")
        #expect(RelayLog.describe(ProviderError.api(.server(statusCode: 502))) == "server(502)")
        #expect(
            RelayLog.describe(ProviderError.insufficientAccess(required: .write))
                == "insufficientAccess(write)"
        )
        #expect(RelayLog.describe(GitHubRESTClientError.notFound) == "notFound(404)")
        #expect(RelayLog.describe(URLError(.notConnectedToInternet)) == "connectivity(-1009)")
    }

    // GitHub

    private nonisolated static func gitHub(
        routes: [String: GitHubRoutingTransport.Reply]
    ) -> (
        GitHubWebhookService<GitHubRoutingTransport>,
        GitHubRoutingTransport
    ) {
        let transport = GitHubRoutingTransport(routes: routes)
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport
        )
        return (GitHubWebhookService(client: client), transport)
    }

    private nonisolated static let gitHubTarget =
        RelayLiveActivityRegistration.Target.github(
            owner: "acme",
            repo: "web",
            runID: 9
        )

    @Test("GitHub: creates a workflow_run + workflow_job hook signed with the relay token")
    func gitHubCreatesHook() async throws {
        let (service, transport) = Self.gitHub(routes: [
            "/repos/acme/web/hooks?per_page=100": .init(body: Data("[]".utf8)),
            "/repos/acme/web/hooks": .init(
                body: Data(#"{"id":55,"config":{"url":"x"}}"#.utf8),
                statusCode: 201
            ),
        ])

        let id = try await service.ensureHook(
            for: Self.gitHubTarget,
            hookURL: Self.hookURL,
            secret: "hook-token-1"
        )

        #expect(id == "55")
        let create = try #require(
            transport.requests.first { $0.httpMethod == "POST" }
        )
        let bodyData = try #require(create.httpBody)
        let body = try #require(
            JSONSerialization.jsonObject(with: bodyData)
                as? [String: Any]
        )
        #expect(body["name"] as? String == "web")
        #expect(body["active"] as? Bool == true)
        #expect(
            body["events"] as? [String] == ["workflow_run", "workflow_job"]
        )
        let config = try #require(body["config"] as? [String: Any])
        #expect(config["url"] as? String == Self.hookURL.absoluteString)
        #expect(config["secret"] as? String == "hook-token-1")
        #expect(config["content_type"] as? String == "json")
        #expect(config["insecure_ssl"] as? String == "0")
    }

    @Test("GitHub: an existing hook with the relay URL is reused, others are ignored")
    func gitHubReusesExistingHook() async throws {
        let list = """
            [{"id":1,"config":{"url":"https://other.example.com/hook"}},
             {"id":2,"config":{"url":"\(Self.hookURL.absoluteString)"}}]
            """
        let (service, transport) = Self.gitHub(routes: [
            "/repos/acme/web/hooks?per_page=100": .init(body: Data(list.utf8))
        ])

        let id = try await service.ensureHook(
            for: Self.gitHubTarget,
            hookURL: Self.hookURL,
            secret: "hook-token-1"
        )

        #expect(id == "2")
        #expect(transport.requests.allSatisfy { $0.httpMethod == "GET" })
    }

    @Test("GitHub: removal deletes exactly that hook; no admin rights throw")
    func gitHubRemovesHook() async throws {
        let (service, transport) = Self.gitHub(routes: [
            "/repos/acme/web/hooks/55": .init(body: Data(), statusCode: 204)
        ])
        try await service.removeHook(for: Self.gitHubTarget, hookID: "55")
        let request = try #require(transport.requests.first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.path == "/repos/acme/web/hooks/55")

        let (denied, _) = Self.gitHub(routes: [
            "/repos/acme/web/hooks?per_page=100": .init(
                body: Data(#"{"message":"Forbidden"}"#.utf8),
                statusCode: 403
            )
        ])
        await #expect(throws: GitHubRESTClientError.forbidden) {
            try await denied.ensureHook(
                for: Self.gitHubTarget,
                hookURL: Self.hookURL,
                secret: "hook-token-1"
            )
        }
    }

    // GitLab

    private nonisolated static let gitLabTarget =
        RelayLiveActivityRegistration.Target.gitlab(
            projectID: 7,
            pipelineID: 31
        )

    @Test("GitLab: creates a pipeline-events-only hook with the relay token")
    func gitLabCreatesHook() async throws {
        let sender = RecordingHookSender(existing: [])
        let service = GitLabWebhookService(
            client: sender,
            apiBaseURL: URL(string: "https://gitlab.example.com/api/v4")!
        )

        let id = try await service.ensureHook(
            for: Self.gitLabTarget,
            hookURL: Self.hookURL,
            secret: "hook-token-1"
        )

        #expect(id == "42")
        let sent = await sender.sent
        #expect(sent.map(\.method) == [.get, .post])
        #expect(sent.map(\.path) == Array(repeating: "projects/7/hooks", count: 2))
        let bodyData = try #require(sent.last?.body)
        let body = try #require(
            JSONSerialization.jsonObject(with: bodyData)
                as? [String: Any]
        )
        #expect(body["url"] as? String == Self.hookURL.absoluteString)
        #expect(body["token"] as? String == "hook-token-1")
        #expect(body["pipeline_events"] as? Bool == true)
        #expect(body["push_events"] as? Bool == false)
        #expect(body["enable_ssl_verification"] as? Bool == true)
        #expect(sent.last?.access == .write)
    }

    @Test("GitLab: reuses the hook with the relay URL, removal deletes it by id")
    func gitLabReusesAndRemoves() async throws {
        let sender = RecordingHookSender(existing: [
            GitLabProjectHook(id: 1, url: "https://other.example.com/hook"),
            GitLabProjectHook(id: 9, url: Self.hookURL.absoluteString),
        ])
        let service = GitLabWebhookService(
            client: sender,
            apiBaseURL: URL(string: "https://gitlab.example.com/api/v4")!
        )

        let id = try await service.ensureHook(
            for: Self.gitLabTarget,
            hookURL: Self.hookURL,
            secret: "hook-token-1"
        )
        try await service.removeHook(for: Self.gitLabTarget, hookID: id)

        #expect(id == "9")
        let sent = await sender.sent
        #expect(sent.map(\.method) == [.get, .delete])
        #expect(sent.last?.path == "projects/7/hooks/9")
    }
}

/// `GitLabSessionRequestSending` that records requests and answers the
/// hook endpoints.
private actor RecordingHookSender: GitLabSessionRequestSending {
    nonisolated struct Sent: Sendable {
        let method: GitLabHTTPMethod
        let path: String
        let body: Data?
        let access: GitLabAPIRequestAccess
    }

    private let existing: [GitLabProjectHook]
    private(set) var sent: [Sent] = []

    init(existing: [GitLabProjectHook]) {
        self.existing = existing
    }

    func send<Response>(
        _ endpoint: GitLabAPIRequest<Response>
    ) async throws(GitLabSessionClientError) -> Response {
        sent.append(
            Sent(
                method: endpoint.method,
                path: endpoint.pathComponents.joined(separator: "/"),
                body: endpoint.body,
                access: endpoint.requiredAccess
            )
        )
        if Response.self == [GitLabProjectHook].self {
            return existing as! Response
        }
        if Response.self == GitLabProjectHook.self {
            return GitLabProjectHook(id: 42, url: nil) as! Response
        }
        return GitLabEmptyResponse() as! Response
    }
}
