import Foundation
import Observation

/// Web sign-in failure as the sheet renders it — the same shape the
/// GitLab OAuth sign-in model speaks, so the landing callouts render
/// either provider's failures without knowing which flow produced them.
nonisolated enum GitHubWebSignInFailure:
    Equatable,
    Sendable,
    CustomStringConvertible
{
    case authentication(GitHubOAuthSignInError)
    case storage(GitLabCredentialStoreError)

    var description: String {
        switch self {
        case let .authentication(error):
            error.description
        case let .storage(error):
            error.description
        }
    }
}

@MainActor
@Observable
final class GitHubOAuthSignInModel {
    /// Composed once per app run from the build's runtime
    /// configuration: a web flow needs both the Client ID and the
    /// client secret; missing either keeps the Device Flow.
    private let webFlowConfiguration: GitHubOAuthConfiguration?

    private(set) var isSubmitting = false
    private(set) var failure: GitHubWebSignInFailure?

    let appSession: AppSession

    private let authenticator: any GitHubWebAuthenticating

    init(
        authenticator: any GitHubWebAuthenticating,
        appSession: AppSession,
        webFlowConfiguration: GitHubOAuthConfiguration?
    ) {
        self.authenticator = authenticator
        self.appSession = appSession
        self.webFlowConfiguration = webFlowConfiguration
    }

    /// Only builds with both a baked-in Client ID and client secret
    /// can run the web flow; the rest sign in through Device Flow.
    var isConfigured: Bool {
        webFlowConfiguration != nil
    }

    var canSubmit: Bool {
        isConfigured && !isSubmitting
    }

    func signIn() async {
        guard !isSubmitting else {
            return
        }
        guard let configuration = webFlowConfiguration else {
            return
        }

        failure = nil
        isSubmitting = true
        defer {
            isSubmitting = false
        }

        let session: GitLabStoredSession

        do {
            session = try await authenticator.authenticate(
                configuration: configuration
            )
        } catch {
            guard !Task.isCancelled else {
                return
            }
            failure = .authentication(error)
            return
        }

        guard !Task.isCancelled else {
            return
        }

        do {
            try await appSession.establish(session)
        } catch {
            failure = .storage(error)
        }
    }

    private static func composedWebFlowConfiguration()
        -> GitHubOAuthConfiguration?
    {
        GitHubDeviceFlowRuntimeConfiguration
            .githubComWebFlowConfiguration()
    }
}

extension GitHubOAuthSignInModel {
    /// The complete web flow configuration baked into the build, or
    /// nil — the gate the landing pill and the sheet both read, so
    /// the two never disagree.
    static var webFlowConfiguration: GitHubOAuthConfiguration? {
        composedWebFlowConfiguration()
    }

    static var isWebFlowConfigured: Bool {
        webFlowConfiguration != nil
    }
}

/// The sign-in seam the sheet drives — the same shape as the GitLab
/// OAuth authenticating contract, so both sheets share one pattern.
@MainActor
protocol GitHubWebAuthenticating: Sendable {
    func authenticate(
        configuration: GitHubOAuthConfiguration
    ) async throws(GitHubOAuthSignInError) -> GitLabStoredSession
}

extension GitHubOAuthAuthenticator: GitHubWebAuthenticating {}
