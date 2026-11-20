import Foundation
import Testing
@testable import GitMobile

@MainActor
@Suite("GitHub Device Flow sign-in model")
struct GitHubDeviceFlowSignInModelTests {
    @Test("Start requests codes and waits for authorization")
    func startShowsCode() async throws {
        let deviceFlow = StubDeviceFlow(
            startOutcome: .success(makeCodes()),
            pollOutcomes: [.pending]
        )
        let appSession = makeSession()

        let model = GitHubDeviceFlowSignInModel(
            deviceFlow: deviceFlow,
            authenticator: makeAuthenticator(deviceFlow: deviceFlow),
            appSession: appSession,
            bakedInClientID: "cid"
        )

        model.start()

        await waitUntil { model.userCode != nil }
        #expect(model.userCode == "ABCD-1234")
        #expect(model.isWaitingForAuthorization)
    }

    @Test("An unconfigured build cannot start and reports itself")
    func unconfiguredBuildCannotStart() async {
        let deviceFlow = StubDeviceFlow(
            startOutcome: .success(makeCodes()),
            pollOutcomes: []
        )
        let model = GitHubDeviceFlowSignInModel(
            deviceFlow: deviceFlow,
            authenticator: makeAuthenticator(deviceFlow: deviceFlow),
            appSession: makeSession(),
            bakedInClientID: nil
        )

        #expect(!model.isConfigured)
        #expect(!model.canStart)

        model.start()
        #expect(!model.isWaitingForAuthorization)
    }

    @Test("Cancellation clears the running state without a failure")
    func cancelStopsTheRun() async throws {
        let gate = AsyncStream<Void>.makeStream()
        let deviceFlow = StubDeviceFlow(
            startOutcome: .success(makeCodes()),
            pollOutcomes: [.pending],
            // Block the first poll until the stream fires.
            pollGate: gate.stream
        )
        let model = makeModel(deviceFlow: deviceFlow)

        model.start()
        await waitUntil { model.isWaitingForAuthorization }

        model.cancel()

        await waitUntil { !model.isWaitingForAuthorization }
        #expect(model.failure == nil)
    }

    @Test("Denial surfaces failure and exits the running state")
    func denialSurfacesFailure() async throws {
        let deviceFlow = StubDeviceFlow(
            startOutcome: .success(makeCodes()),
            pollOutcomes: [.denied]
        )
        let model = makeModel(deviceFlow: deviceFlow)

        model.start()

        await waitUntil { model.failure != nil }
        #expect(model.failure == .signIn(.denied))
        #expect(!model.isWaitingForAuthorization)
    }

    @Test("Expiry surfaces failure and exits the running state")
    func expirySurfacesFailure() async throws {
        let deviceFlow = StubDeviceFlow(
            startOutcome: .success(makeCodes()),
            pollOutcomes: [.expired]
        )
        let model = makeModel(deviceFlow: deviceFlow)

        model.start()

        await waitUntil { model.failure != nil }
        #expect(model.failure == .signIn(.expired))
    }

    @Test("Errors from starting fail immediately without showing codes")
    func startErrorSurfacesFailure() async throws {
        let deviceFlow = StubDeviceFlow(
            startOutcome: .failure(.missingClientID),
            pollOutcomes: []
        )
        let model = makeModel(deviceFlow: deviceFlow)

        model.start()

        await waitUntil { model.failure != nil }
        #expect(model.failure == .deviceFlow(.missingClientID))
        #expect(model.userCode == nil)
    }

    // MARK: - Helpers

    private func makeModel(
        deviceFlow: StubDeviceFlow? = nil
    ) -> GitHubDeviceFlowSignInModel {
        let flow = deviceFlow ?? StubDeviceFlow(
            startOutcome: .success(makeCodes()),
            pollOutcomes: []
        )
        return GitHubDeviceFlowSignInModel(
            deviceFlow: flow,
            authenticator: makeAuthenticator(deviceFlow: flow),
            appSession: makeSession(),
            bakedInClientID: "cid"
        )
    }

    private func makeAuthenticator(
        deviceFlow: StubDeviceFlow
    ) -> GitHubDeviceFlowAuthenticator<StubDeviceFlow, GitHubStubTransport> {
        GitHubDeviceFlowAuthenticator(
            deviceFlow: deviceFlow,
            transport: GitHubStubTransport(
                outcome: .response(
                    Data(#"{"login":"octocat","id":1}"#.utf8),
                    try! makeHTTPResponse(statusCode: 200)
                )
            )
        )
    }

    private func makeSession() -> AppSession {
        AppSession(
            credentialStore: InMemoryGitLabCredentialStore()
        )
    }

    private func makeCodes() -> GitHubDeviceFlowSession {
        GitHubDeviceFlowSession(
            deviceCode: "DEV123",
            userCode: "ABCD-1234",
            verificationURI: URL(string: "https://github.com/login/device")!,
            expiresIn: 900,
            interval: 5
        )
    }

    private func makeHTTPResponse(statusCode: Int) throws -> HTTPURLResponse {
        let url = try #require(URL(string: "https://api.github.com/user"))
        return try #require(
            HTTPURLResponse(
                url: url,
                statusCode: statusCode,
                httpVersion: "HTTP/2",
                headerFields: nil
            )
        )
    }

    /// Polls with 1 ms pauses until the condition holds or the clock
    /// runs out, so the test never deadlocks on a stuck task.
    private func waitUntil(
        timeout: TimeInterval = 5,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }
}

/// One in-memory device-flow operation set: `start` answers with the
/// given outcome, each `poll` consumes the next queued outcome (or
/// keeps answering pending) — plus an optional gate for cancellation.
private final class StubDeviceFlow: GitHubDeviceFlowOperating, @unchecked Sendable {
    enum StartOutcome {
        case success(GitHubDeviceFlowSession)
        case failure(GitHubDeviceFlowError)
    }

    private let startOutcome: StartOutcome
    private var pollOutcomes: [GitHubDeviceFlowPollOutcome]
    private let pollGate: AsyncStream<Void>?
    private var pollGateIndex = 0

    init(
        startOutcome: StartOutcome,
        pollOutcomes: [GitHubDeviceFlowPollOutcome],
        pollGate: AsyncStream<Void>? = nil
    ) {
        self.startOutcome = startOutcome
        self.pollOutcomes = pollOutcomes
        self.pollGate = pollGate
    }

    func start(
        host: GitHubHost,
        clientID: String
    ) async throws(GitHubDeviceFlowError) -> GitHubDeviceFlowSession {
        switch startOutcome {
        case let .success(codes):
            return codes
        case let .failure(error):
            throw error
        }
    }

    func poll(
        host: GitHubHost,
        clientID: String,
        deviceCode: String
    ) async throws(GitHubDeviceFlowError) -> GitHubDeviceFlowPollOutcome {
        if let pollGate {
            // First call waits to be released, modelling a poll that
            // is still in flight when the test cancels the run.
            if pollGateIndex == 0 {
                pollGateIndex += 1
                _ = await pollGate.first { _ in true }
            }
        }

        guard !pollOutcomes.isEmpty else {
            return .pending
        }
        return pollOutcomes.removeFirst()
    }
}
