import Foundation

nonisolated struct GitHubUserSummary: Codable, Equatable, Sendable {
    let id: Int
    let login: String
    let name: String?
    let avatarURL: URL?

    var displayName: String {
        if
            let name,
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return name.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        }

        return login
    }

    var avatarInitial: String {
        displayName.first.map { String($0).uppercased() } ?? "?"
    }
}

/// Spike-scoped GitHub credential. PAT-only for the read-only horizon;
/// OAuth comes with real Phase C work.
nonisolated enum GitHubCredential:
    Codable,
    Equatable,
    Sendable
{
    case personalAccessToken(String)

    var kind: String {
        switch self {
        case .personalAccessToken:
            "personalAccessToken"
        }
    }

    var authorization: GitHubAuthorization {
        switch self {
        case let .personalAccessToken(token):
            .personalAccessToken(token)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case token
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        let kind = try container.decode(String.self, forKey: .kind)
        guard kind == "personalAccessToken" else {
            throw DecodingError.dataCorruptedError(
                forKey: .kind,
                in: container,
                debugDescription: "Unknown GitHub credential kind: \(kind)"
            )
        }
        self = .personalAccessToken(
            try container.decode(String.self, forKey: .token)
        )
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(
            keyedBy: CodingKeys.self
        )
        try container.encode(kind, forKey: .kind)
        switch self {
        case let .personalAccessToken(token):
            try container.encode(token, forKey: .token)
        }
    }
}

/// SPIKE: lets the GitHub adapter pull the PAT out of the GitLab
/// credential envelope it rides in.
nonisolated extension GitLabCredential {
    var spikePersonalAccessToken: String? {
        if case let .personalAccessToken(token) = authorization {
            return token
        }
        return nil
    }
}

/// Spike-scoped stored session for GitHub accounts. Kept separate from
/// `GitLabStoredSession` on purpose: it encodes GitHub's real contract
/// (no OAuth metadata, no scope validation) instead of pretending the
/// GitLab session struct fits.
nonisolated struct GitHubStoredSession:
    Codable,
    Equatable,
    Sendable
{
    let host: GitHubHost
    let user: GitHubUserSummary
    let credential: GitHubCredential

    init(
        host: GitHubHost,
        user: GitHubUserSummary,
        credential: GitHubCredential
    ) {
        self.host = host
        self.user = user
        self.credential = credential
    }

    /// SPIKE: the credential store, account index, and `AppSession`
    /// still speak `GitLabStoredSession`, so the GitHub session rides
    /// in that container with `providerID: "github"`. Decoding throws
    /// when the PAT is empty — the only validation GitHub offers.
    /// A dedicated GitHub storage path is Phase C work.
    func spikeGitLabStoredSession() throws(GitLabStoredSessionError) -> GitLabStoredSession {
        let gitLabHost: GitLabHost
        do {
            gitLabHost = try GitLabHost(host.siteURL.absoluteString)
        } catch {
            throw .unexpectedProvider
        }

        let credential: GitLabCredential
        do {
            credential = try GitLabCredential.personalAccessToken(
                credentialToken
            )
        } catch {
            throw .unexpectedCredential
        }

        do {
            return try GitLabStoredSession(
                host: gitLabHost,
                user: GitLabUserSummary(
                    id: user.id,
                    username: user.login,
                    name: user.name ?? "",
                    avatarURL: user.avatarURL
                ),
                providerID: GitHubProvider.manifest.id,
                oauthApplicationID: nil,
                personalAccessTokenMetadata: nil,
                credential: credential
            )
        } catch {
            throw .unexpectedCredential
        }
    }

    static func spikeInit(
        from session: GitLabStoredSession
    ) throws(GitLabStoredSessionError) -> Self {
        guard session.providerID == GitHubProvider.manifest.id else {
            throw .unexpectedProvider
        }
        guard let token = session.credential.spikePersonalAccessToken else {
            throw .unexpectedCredential
        }

        let host: GitHubHost
        do {
            host = try GitHubHost(
                session.host.siteURL.absoluteString
            )
        } catch {
            throw .unexpectedProvider
        }

        return Self(
            host: host,
            user: GitHubUserSummary(
                id: session.user.id,
                login: session.user.username,
                name: session.user.name,
                avatarURL: session.user.avatarURL
            ),
            credential: .personalAccessToken(token)
        )
    }

    var credentialToken: String {
        switch credential {
        case let .personalAccessToken(token):
            token
        }
    }
}
