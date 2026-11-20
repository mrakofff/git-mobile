import Foundation
import Observation

nonisolated enum GitHubDeviceFlowSignInFailure:
    Equatable,
    Sendable,
    CustomStringConvertible
{
    case configuration(GitHubDeviceFlowConfigurationError)
    case deviceFlow(GitHubDeviceFlowError)
    case signIn(GitHubDeviceFlowSignInError)
    case storage(GitLabCredentialStoreError)
    case missingClientID

    var description: String {
        switch self {
        case let .configuration(error):
            error.description
        case let .deviceFlow(error):
            error.description
        case let .signIn(error):
            error.description
        case let .storage(error):
            error.description
        case .missingClientID:
            "This build has no GitHub App registered for device sign-in."
        }
    }
}

@MainActor
@Observable
final class GitHubDeviceFlowSignInModel {
    private(set) var deviceFlowState = GitHubDeviceFlowState.idle
    /// True while the initial `device/code` request is in flight —
    /// before codes arrive, `deviceFlowState` is still idle.
    private(set) var isStarting = false
    private(set) var failure: GitHubDeviceFlowSignInFailure?

    private var pollingTask: Task<Void, Never>?

    private let deviceFlow: any GitHubDeviceFlowOperating
    private let authenticator: any GitHubDeviceFlowAuthenticating
    let appSession: AppSession
    private let bakedInClientID: String?

    init(
        deviceFlow: any GitHubDeviceFlowOperating,
        authenticator: any GitHubDeviceFlowAuthenticating,
        appSession: AppSession,
        bakedInClientID: String?
    ) {
        self.deviceFlow = deviceFlow
        self.authenticator = authenticator
        self.appSession = appSession
        self.bakedInClientID = bakedInClientID
    }

    /// Only builds with a baked-in `GITHUB_COM_OAUTH_CLIENT_ID` can
    /// run Device Flow; unconfigured builds point at the token path.
    var isConfigured: Bool {
        bakedInClientID != nil
    }

    var canStart: Bool {
        isConfigured && !deviceFlowState.isRunning && !isStarting
    }

    var isBusy: Bool {
        isStarting || deviceFlowState.isRunning
    }

    /// The large user code the user types into the activation page.
    var userCode: String? {
        deviceFlowState.awaitingCode?.userCode
    }

    /// The verification page with the code prefilled, so the user
    /// only taps Continue in the browser.
    var verificationURI: URL? {
        guard let codes = deviceFlowState.awaitingCode else {
            return nil
        }
        var components = URLComponents(
            url: codes.verificationURI,
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "user_code", value: codes.userCode)
        ]
        return components?.url ?? codes.verificationURI
    }

    var isWaitingForAuthorization: Bool {
        deviceFlowState.isRunning
    }

    func start() {
        guard canStart else {
            return
        }

        failure = nil
        isStarting = true
        pollingTask?.cancel()
        pollingTask = Task {
            await runDeviceFlow()
        }
    }

    func cancel() {
        pollingTask?.cancel()
        pollingTask = nil
        deviceFlowState = .idle
        isStarting = false
    }

    private func runDeviceFlow() async {
        let clientID = bakedInClientID ?? ""

        let codes: GitHubDeviceFlowSession
        do {
            codes = try await deviceFlow.start(
                host: .cloud,
                clientID: clientID
            )
        } catch {
            guard !Task.isCancelled else {
                return
            }
            recordFailure(.deviceFlow(error))
            return
        }

        guard !Task.isCancelled else {
            return
        }
        isStarting = false
        deviceFlowState = .awaitingCode(codes)

        do {
            let session = try await authenticator.authenticate(
                host: .cloud,
                clientID: clientID,
                codes: codes
            )
            guard !Task.isCancelled else {
                return
            }
            try await appSession.establish(session)
            deviceFlowState = .idle
        } catch is CancellationError {
            return
        } catch let error as GitHubDeviceFlowSignInFailure {
            guard !Task.isCancelled else {
                return
            }
            recordFailure(error)
        } catch let error as GitHubDeviceFlowSignInError {
            guard !Task.isCancelled else {
                return
            }
            recordFailure(.signIn(error))
        } catch {
            guard !Task.isCancelled else {
                return
            }
            recordFailure(.storage(.corruptData))
        }
    }

    private func recordFailure(_ failure: GitHubDeviceFlowSignInFailure) {
        deviceFlowState = .idle
        isStarting = false
        self.failure = failure
    }
}

/// Phases of a device sign-in run, in display order.
nonisolated enum GitHubDeviceFlowState: Equatable, Sendable {
    case idle
    case awaitingCode(GitHubDeviceFlowSession)
    /// Same codes, polling under way after the code reveal.
    case polling(GitHubDeviceFlowSession)

    var isRunning: Bool {
        self != .idle
    }

    var awaitingCode: GitHubDeviceFlowSession? {
        switch self {
        case .idle:
            nil
        case let .awaitingCode(codes), let .polling(codes):
            codes
        }
    }
}
