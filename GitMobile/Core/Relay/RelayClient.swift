import Foundation

/// One tracked pipeline handed to the relay: the identifiers that let
/// the relay match an incoming webhook to the activity, plus the static
/// attributes the Live Activity shows. No Git credential ever goes into
/// it. Mirrors `relay/CONTRACT.md` → `POST /v1/live-activities`.
nonisolated struct RelayLiveActivityRegistration:
    Equatable,
    Encodable,
    Sendable
{
    enum Target: Equatable, Sendable {
        case gitlab(projectID: Int, pipelineID: Int)
        case github(owner: String, repo: String, runID: Int)
        case bitbucket(workspace: String, repoSlug: String, pipelineUUID: String)

        /// Wire value of `provider` in `relay/CONTRACT.md`.
        var provider: String {
            switch self {
            case .gitlab: "gitlab"
            case .github: "github"
            case .bitbucket: "bitbucket"
            }
        }

        /// The project (not the pipeline) the webhook lives on.
        var projectIdentifier: String {
            switch self {
            case let .gitlab(projectID, _):
                "gitlab:\(projectID)"
            case let .github(owner, repo, _):
                "github:\(owner)/\(repo)".lowercased()
            case let .bitbucket(workspace, repoSlug, _):
                "bitbucket:\(workspace)/\(repoSlug)".lowercased()
            }
        }
    }

    let activityID: String
    let pushToken: String
    /// `sandbox` for developer builds, `production` once a build is
    /// signed for TestFlight or the App Store. The decode helper keeps
    /// the wire spelling from the contract.
    let environment: String
    let target: Target
    let attributes: RelayActivityAttributes
}

/// Static part of the activity, mirrored from
/// `PipelineActivityAttributes`.
nonisolated struct RelayActivityAttributes:
    Equatable,
    Codable,
    Sendable
{
    var projectPath: String
    var ref: String
    var pipelineNumber: Int
    var webURL: URL?

    init(_ attributes: PipelineActivityAttributes) {
        projectPath = attributes.projectPath
        ref = attributes.ref
        pipelineNumber = attributes.pipelineNumber
        webURL = attributes.webURL
    }
}

/// One standing "All on ref / All in project" subscription handed to the
/// relay together with the push-to-start token. Only identifiers: a
/// subscription never carries a Git credential.
nonisolated struct RelayPushToStartSubscription:
    Equatable,
    Encodable,
    Sendable
{
    /// The project (not the pipeline) the webhook lives on.
    enum Target: Equatable, Sendable {
        case gitlab(projectID: Int)
        case github(owner: String, repo: String)

        var provider: String {
            switch self {
            case .gitlab: "gitlab"
            case .github: "github"
            }
        }
    }

    let target: Target
    /// Branch or tag; `nil` follows the whole project.
    let ref: String?
}

/// The push-to-start token plus the subscription list it covers, sent
/// on every subscription change. Mirrors `relay/CONTRACT.md` →
/// `POST /v1/push-to-start`.
nonisolated struct RelayPushToStartRegistration:
    Equatable,
    Encodable,
    Sendable
{
    let pushToken: String
    /// `sandbox` / `production`, same rules as the activity token.
    let environment: String
    let subscriptions: [RelayPushToStartSubscription]
}

extension RelayLiveActivityRegistration.Target:
    Encodable
{
    private enum ProviderKeys: String, CodingKey {
        case gitlab, github, bitbucket
    }

    private enum CodingKeys: String, CodingKey {
        case projectID, pipelineID
        case owner, repo, runID
        case workspace, repoSlug, pipelineUUID
    }

    /// `relay/CONTRACT.md`: exactly one provider key holding the ids.
    func encode(to encoder: any Encoder) throws {
        var outer = encoder.container(keyedBy: ProviderKeys.self)
        switch self {
        case let .gitlab(projectID, pipelineID):
            var container = outer.nestedContainer(keyedBy: CodingKeys.self, forKey: .gitlab)
            try container.encode(projectID, forKey: .projectID)
            try container.encode(pipelineID, forKey: .pipelineID)
        case let .github(owner, repo, runID):
            var container = outer.nestedContainer(keyedBy: CodingKeys.self, forKey: .github)
            try container.encode(owner, forKey: .owner)
            try container.encode(repo, forKey: .repo)
            try container.encode(runID, forKey: .runID)
        case let .bitbucket(workspace, repoSlug, pipelineUUID):
            var container = outer.nestedContainer(keyedBy: CodingKeys.self, forKey: .bitbucket)
            try container.encode(workspace, forKey: .workspace)
            try container.encode(repoSlug, forKey: .repoSlug)
            try container.encode(pipelineUUID, forKey: .pipelineUUID)
        }
    }
}

extension RelayPushToStartSubscription.Target: Encodable {
    private enum ProviderKeys: String, CodingKey {
        case gitlab, github
    }

    private enum CodingKeys: String, CodingKey {
        case projectID
        case owner, repo
    }

    /// Same nesting as the activity target, but only project ids.
    func encode(to encoder: any Encoder) throws {
        var outer = encoder.container(keyedBy: ProviderKeys.self)
        switch self {
        case let .gitlab(projectID):
            var container = outer.nestedContainer(keyedBy: CodingKeys.self, forKey: .gitlab)
            try container.encode(projectID, forKey: .projectID)
        case let .github(owner, repo):
            var container = outer.nestedContainer(keyedBy: CodingKeys.self, forKey: .github)
            try container.encode(owner, forKey: .owner)
            try container.encode(repo, forKey: .repo)
        }
    }
}

nonisolated struct RelayEnvironment:
    Equatable,
    Sendable
{
    let rawValue: String

    /// Local developer builds talk to the APNs sandbox; TestFlight and
    /// App Store builds talk to production. Compile-time DEBUG covers
    /// the personal builds; cibuild/App Store archives are Release.
    /// A manually archived Release still reports production — for those
    /// the relay sees 410/BadDeviceToken and stops at once, which is
    /// the safe failure direction.
    static func current(isDebugConfiguration: Bool) -> RelayEnvironment {
        isDebugConfiguration
            ? RelayEnvironment(rawValue: "sandbox")!
            : RelayEnvironment(rawValue: "production")!
    }

    init?(rawValue: String) {
        switch rawValue {
        case "sandbox", "production":
            self.rawValue = rawValue
        default:
            return nil
        }
    }
}

/// Talks to the update relay: registers a Live Activity push token so
/// webhook events can keep the card fresh in the background, and
/// unregisters it.
/// Requests carry `X-Install-Id` + `Authorization: Bearer` from
/// `RelayInstallIdentity`. A well-behaved failure mode matters more
/// than completeness here: every failure is swallowed into `nil`/`false`
/// (the reason goes to `RelayLog`) and the app keeps updating locally.
@MainActor
final class RelayClient {
    private let baseURL: URL
    private let session: URLSession
    private let identityProvider: @MainActor () throws -> RelayInstallIdentity

    init(
        baseURL: URL,
        session: URLSession = RelayClient.urlSession,
        identityProvider: @escaping @MainActor () throws -> RelayInstallIdentity = {
            try RelayInstallIdentity.loadOrCreate()
        }
    ) {
        self.baseURL = baseURL
        self.session = session
        self.identityProvider = identityProvider
    }

    static var urlSession: URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }

    /// Why a relay call produced nothing. Only facts, no secrets.
    enum Failure: Error, Equatable, Sendable, CustomStringConvertible {
        case encoding
        case identityUnavailable
        case network(URLError.Code)
        case invalidResponse
        case http(statusCode: Int)
        case badResponseBody
        case badHookURL

        var description: String {
            switch self {
            case .encoding: "encoding"
            case .identityUnavailable: "identity"
            case let .network(code): "network(\(code.rawValue))"
            case .invalidResponse: "invalidResponse"
            case let .http(statusCode): "http(\(statusCode))"
            case .badResponseBody: "badResponseBody"
            case .badHookURL: "badHookURL"
            }
        }
    }

    /// Registers or refreshes a tracked pipeline. Returns the webhook
    /// URL the relay wants the Git host to post to (`hookURL`), or
    /// `nil` when the relay did not accept the registration; the caller
    /// stays local regardless.
    func register(
        _ registration: RelayLiveActivityRegistration
    ) async -> URL? {
        try? await registerReportingFailure(registration).get()
    }

    /// Same as `register`, but says why nothing came back.
    func registerReportingFailure(
        _ registration: RelayLiveActivityRegistration
    ) async -> Result<URL, Failure> {
        guard let body = Self.encode(registration) else {
            return .failure(.encoding)
        }
        let url = baseURL.appendingPathComponent("v1/live-activities")
        let data: Data
        switch await send(.post, url: url, body: body) {
        case let .success(received):
            data = received
        case let .failure(failure):
            return .failure(failure)
        }
        guard
            let response = try? JSONDecoder().decode(
                RegisterResponse.self,
                from: data
            )
        else {
            return .failure(.badResponseBody)
        }
        guard
            let hookURL = URL(string: response.hookURL),
            ["https", "http"].contains(hookURL.scheme?.lowercased())
        else {
            return .failure(.badHookURL)
        }
        return .success(hookURL)
    }

    private struct RegisterResponse: Decodable {
        let hookURL: String
    }

    /// Registers (or replaces) the install's push-to-start token and its
    /// subscription list. Returns the webhook URL the Git host should
    /// post to, or `nil` when the relay refused; the caller stays local
    /// either way.
    func registerPushToStartReportingFailure(
        _ registration: RelayPushToStartRegistration
    ) async -> Result<URL, Failure> {
        guard let body = Self.encode(registration) else {
            return .failure(.encoding)
        }
        let url = baseURL.appendingPathComponent("v1/push-to-start")
        let data: Data
        switch await send(.post, url: url, body: body) {
        case let .success(received):
            data = received
        case let .failure(failure):
            return .failure(failure)
        }
        guard
            let response = try? JSONDecoder().decode(
                RegisterResponse.self,
                from: data
            )
        else {
            return .failure(.badResponseBody)
        }
        guard
            let hookURL = URL(string: response.hookURL),
            ["https", "http"].contains(hookURL.scheme?.lowercased())
        else {
            return .failure(.badHookURL)
        }
        return .success(hookURL)
    }

    /// Convenience wrapper: `nil` instead of the failure reason.
    func registerPushToStart(
        _ registration: RelayPushToStartRegistration
    ) async -> URL? {
        try? await registerPushToStartReportingFailure(registration).get()
    }

    /// Removes the push-to-start registration (token + subscriptions).
    func removePushToStart() async {
        let url = baseURL.appendingPathComponent("v1/push-to-start")
        switch await send(.delete, url: url, body: nil) {
        case .success:
            RelayLog.log("relay push-to-start unregistered")
        case let .failure(failure):
            RelayLog.log("relay push-to-start unregistration failed: \(failure)")
        }
    }

    /// Stops server-side tracking for an activity.
    func unregister(activityID: String) async {
        guard
            let encoded = activityID
                .addingPercentEncoding(
                    withAllowedCharacters: .urlPathAllowed
                )
        else {
            return
        }
        let url = baseURL.appendingPathComponent(
            "v1/live-activities/\(encoded)"
        )
        switch await send(.delete, url: url, body: nil) {
        case .success:
            RelayLog.log("relay unregister ok")
        case let .failure(failure):
            RelayLog.log("relay unregister failed: \(failure)")
        }
    }

    private enum Method: String {
        case post
        case delete
    }

    /// The response body when the relay answered 2xx; the reason otherwise.
    private func send(
        _ method: Method,
        url: URL,
        body: Data?
    ) async -> Result<Data, Failure> {
        guard let identity = try? identityProvider() else {
            return .failure(.identityUnavailable)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(identity.installID.uuidString, forHTTPHeaderField: "X-Install-Id")
        request.setValue(identity.authorizationHeader, forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure(.invalidResponse)
            }
            // 401 means the relay lost our row (restored from backup,
            // server reset). Delete and regenerate on next call.
            if http.statusCode == 401 {
                RelayInstallIdentity.delete()
            }
            return (200..<300).contains(http.statusCode)
                ? .success(data)
                : .failure(.http(statusCode: http.statusCode))
        } catch {
            // Network hiccups are normal; the activity keeps updating
            // locally while the app is alive.
            return .failure(
                .network((error as? URLError)?.code ?? .unknown)
            )
        }
    }

    static func encode(
        _ registration: RelayLiveActivityRegistration
    ) -> Data? {
        struct WireBody: Encodable {
            private enum CodingKeys: String, CodingKey {
                case activityID = "activityId"
                case pushToken, environment, provider, target, attributes
            }

            let activityID: String
            let pushToken: String
            let environment: String
            let provider: String
            let target: RelayLiveActivityRegistration.Target
            let attributes: RelayActivityAttributes
        }
        let wire = WireBody(
            activityID: registration.activityID,
            pushToken: registration.pushToken,
            environment: registration.environment,
            provider: registration.target.provider,
            target: registration.target,
            attributes: registration.attributes
        )
        return try? JSONEncoder().encode(wire)
    }

    static func encode(
        _ registration: RelayPushToStartRegistration
    ) -> Data? {
        /// A subscription's provider key is redundant with its target;
        /// the wire shape expects it as a sibling field.
        struct Subscribed: Encodable {
            let provider: String
            let target: RelayPushToStartSubscription.Target
            let ref: String?
        }
        struct WireBody: Encodable {
            let pushToken: String
            let environment: String
            let subscriptions: [Subscribed]
        }
        let wire = WireBody(
            pushToken: registration.pushToken,
            environment: registration.environment,
            subscriptions: registration.subscriptions.map {
                Subscribed(
                    provider: $0.target.provider,
                    target: $0.target,
                    ref: $0.ref
                )
            }
        )
        return try? JSONEncoder().encode(wire)
    }
}
