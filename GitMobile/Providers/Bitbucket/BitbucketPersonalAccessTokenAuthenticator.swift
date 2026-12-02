import Foundation

nonisolated enum BitbucketSignInError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case emptyToken
    /// 401: the token is wrong, expired or revoked.
    case invalidToken
    /// 403: `missingScopes` is what Bitbucket named in the body.
    case missingScopes([String])
    /// Anything else, kept typed so the form can show Bitbucket's own
    /// wording (offline, rate limit, unreadable response, …).
    case request(BitbucketRESTClientError)

    static let requiredScopes = [
        "read:user:bitbucket",
        "read:workspace:bitbucket",
        "read:repository:bitbucket",
    ]

    var description: String {
        switch self {
        case .emptyToken:
            "Paste a Bitbucket API token to continue."
        case .invalidToken:
            "This API token is invalid or has expired. Create a new token and try again."
        case let .missingScopes(scopes):
            if scopes.isEmpty {
                "This API token is missing a required scope. It needs "
                    + Self.requiredScopes.joined(separator: ", ") + "."
            } else {
                "This API token is missing the required scope: "
                    + scopes.joined(separator: ", ") + "."
            }
        case let .request(error):
            error.description
        }
    }

    var debugDescription: String {
        description
    }

    var errorDescription: String? {
        description
    }
}

nonisolated protocol BitbucketPersonalAccessTokenAuthenticating: Sendable {
    func authenticate(
        token: String
    ) async throws(BitbucketSignInError) -> BitbucketStoredSession
}

/// Validates an API token with `GET /user`. The typed
/// `BitbucketRESTClientError` is caught here, before any mapping into
/// `GitLabAPIError`, because that mapping drops the 403 scope names.
nonisolated struct BitbucketPersonalAccessTokenAuthenticator<Transport>:
    BitbucketPersonalAccessTokenAuthenticating,
    Sendable
where Transport: GitLabHTTPTransport {
    private let transport: Transport

    init(transport: Transport) {
        self.transport = transport
    }

    @concurrent
    func authenticate(
        token: String
    ) async throws(BitbucketSignInError) -> BitbucketStoredSession {
        let normalizedToken = token.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !normalizedToken.isEmpty else {
            throw .emptyToken
        }

        let client = BitbucketRESTClient(
            authorization: BitbucketAuthorization(
                token: normalizedToken
            ),
            transport: transport
        )

        do {
            let user = try await client.send(
                BitbucketRESTRequest<BitbucketUser>.json(path: "user")
            )
            return BitbucketStoredSession(
                user: user,
                token: normalizedToken
            )
        } catch BitbucketRESTClientError.unauthenticated {
            throw .invalidToken
        } catch let BitbucketRESTClientError.forbidden(scopes) {
            throw .missingScopes(scopes)
        } catch {
            throw .request(error)
        }
    }
}
