import Foundation

nonisolated enum GitHubSignInError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case invalidHost(GitHubHostError)
    case emptyToken
    case invalidToken
    case forbidden
    case unsupportedResponse

    var description: String {
        switch self {
        case let .invalidHost(error):
            error.description
        case .emptyToken:
            "Paste a GitHub personal access token to continue."
        case .invalidToken:
            "GitHub rejected this access token. Check that it has not expired or been revoked."
        case .forbidden:
            "This access token cannot read your GitHub account."
        case .unsupportedResponse:
            "GitHub returned an authentication response that \(GitLabAppBranding.appName) could not read."
        }
    }

    var debugDescription: String {
        description
    }

    var errorDescription: String? {
        description
    }
}

nonisolated protocol GitHubPersonalAccessTokenAuthenticating: Sendable {
    func authenticate(
        token: String
    ) async throws(GitHubSignInError) -> GitHubStoredSession
}

/// Validates a GitHub PAT by fetching the authenticated user with
/// `Authorization: Bearer <token>`. Unlike GitLab, GitHub exposes no
/// token-metadata endpoint — the `/user` response is the only check
/// available (and `x-oauth-scopes`/fine-grained scopes are not
/// exposed there for PATs, so scope validation is deferred to the
/// actual requests; a token without `repo`/`Contents: read` simply
/// sees fewer repositories).
nonisolated struct GitHubPersonalAccessTokenAuthenticator<Transport>:
    GitHubPersonalAccessTokenAuthenticating,
    Sendable
where Transport: GitLabHTTPTransport {
    private let transport: Transport

    init(transport: Transport) {
        self.transport = transport
    }

    @concurrent
    func authenticate(
        token: String
    ) async throws(GitHubSignInError) -> GitHubStoredSession {
        let normalizedToken = token.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !normalizedToken.isEmpty else {
            throw .emptyToken
        }

        let host = GitHubHost.cloud
        let credential = GitHubCredential.personalAccessToken(
            normalizedToken
        )

        let client = GitHubRESTClient(
            host: host,
            authorization: credential.authorization,
            transport: transport
        )

        do {
            let user = try await client.send(
                GitHubRESTRequest<GitHubUserSummary>.json(
                    path: "user"
                )
            )
            return GitHubStoredSession(
                host: host,
                user: user,
                credential: credential
            )
        } catch GitHubRESTClientError.unauthenticated {
            throw .invalidToken
        } catch GitHubRESTClientError.forbidden {
            throw .forbidden
        } catch {
            throw .unsupportedResponse
        }
    }
}
