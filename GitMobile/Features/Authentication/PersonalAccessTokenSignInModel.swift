import Foundation
import Observation

nonisolated enum PersonalAccessTokenSignInFailure:
    Equatable,
    Sendable,
    CustomStringConvertible
{
    case authentication(PersonalAccessTokenSignInError)
    case githubAuthentication(GitHubSignInError)
    case storage(GitLabCredentialStoreError)

    var description: String {
        switch self {
        case let .authentication(error):
            error.description
        case let .githubAuthentication(error):
            error.description
        case let .storage(error):
            error.description
        }
    }
}

/// SPIKE: lets the PAT sign-in sheet pick which provider the token
/// belongs to. GitHub runs the read-only spike horizon; self-managed
/// instances stay GitLab-only.
nonisolated enum PatSignInProvider:
    Equatable,
    CaseIterable,
    Sendable
{
    case gitlab
    case github
}

@MainActor
@Observable
final class PersonalAccessTokenSignInModel {
    static let gitLabDotComURL = "https://gitlab.com"

    var provider = PatSignInProvider.gitlab {
        didSet {
            if oldValue != provider {
                failure = nil
            }
        }
    }
    var customInstanceURL = "" {
        didSet {
            clearFailureWhenChanged(from: oldValue, to: customInstanceURL)
        }
    }
    var token = "" {
        didSet {
            clearFailureWhenChanged(from: oldValue, to: token)
        }
    }

    private(set) var isSubmitting = false
    private(set) var failure: PersonalAccessTokenSignInFailure?

    /// Blank instance URL means the cloud; a filled host selects a
    /// self-managed instance.
    var isGitLabDotCom: Bool {
        customInstanceURL.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty
    }

    var canSubmit: Bool {
        guard !isSubmitting else {
            return false
        }

        let hasToken = !token.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty

        return hasToken
    }

    var instanceURL: String {
        isGitLabDotCom ? Self.gitLabDotComURL : customInstanceURL
    }

    var hostDisplayURL: String {
        (try? GitLabHost(instanceURL))?.siteURL.absoluteString
            ?? Self.gitLabDotComURL
    }

    var personalAccessTokenSetupURL: URL? {
        if provider == .github {
            // Fine-grained PATs need Contents: read; classic PATs
            // need the repo scope. Both are created at the same page.
            return URL(string: "https://github.com/settings/personal-access-tokens/new")
        }

        guard
            let host = try? GitLabHost(instanceURL),
            var components = URLComponents(
                url: host.siteURL,
                resolvingAgainstBaseURL: false
            )
        else {
            return nil
        }

        components.percentEncodedPath += "/-/user_settings/personal_access_tokens"
        components.queryItems = [
            URLQueryItem(name: "name", value: GitLabAppBranding.appName),
            URLQueryItem(name: "description", value: "\(GitLabAppBranding.appName) for iOS"),
            URLQueryItem(name: "scopes", value: "api"),
        ]
        return components.url
    }

    private let authenticator: any PersonalAccessTokenAuthenticating
    // SPIKE: two typed authenticators instead of an erased
    // provider-generic one — the factory split is Phase C work.
    private let gitHubAuthenticator:
        any GitHubPersonalAccessTokenAuthenticating
    private let appSession: AppSession

    init(
        authenticator: any PersonalAccessTokenAuthenticating,
        gitHubAuthenticator: any GitHubPersonalAccessTokenAuthenticating =
            GitHubPersonalAccessTokenAuthenticator(
                transport: URLSessionGitLabHTTPTransport()
            ),
        appSession: AppSession,
        provider: PatSignInProvider = .gitlab
    ) {
        self.authenticator = authenticator
        self.gitHubAuthenticator = gitHubAuthenticator
        self.appSession = appSession
        self.provider = provider
    }

    func signIn() async {
        guard !isSubmitting else {
            return
        }

        failure = nil
        isSubmitting = true
        defer {
            isSubmitting = false
        }

        switch provider {
        case .gitlab:
            let session: GitLabStoredSession

            do {
                session = try await authenticator.authenticate(
                    instanceURL: instanceURL,
                    token: token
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
                return
            }
        case .github:
            // SPIKE: GitHub signs in through its own authenticator,
            // then rides the GitLab session container so the
            // existing keychain/account-index storage keeps
            // working until Phase C splits storage per provider.
            let session: GitHubStoredSession

            do {
                session = try await gitHubAuthenticator.authenticate(
                    token: token
                )
            } catch {
                guard !Task.isCancelled else {
                    return
                }
                failure = .githubAuthentication(error)
                return
            }

            guard !Task.isCancelled else {
                return
            }

            let storedSession: GitLabStoredSession

            do {
                storedSession = try session.spikeGitLabStoredSession()
            } catch {
                failure = .storage(.corruptData)
                return
            }

            do {
                try await appSession.establish(storedSession)
            } catch {
                failure = .storage(error)
                return
            }
        }

        token = ""
    }

    private func clearFailureWhenChanged<Value: Equatable>(
        from oldValue: Value,
        to newValue: Value
    ) {
        if oldValue != newValue {
            failure = nil
        }
    }
}
