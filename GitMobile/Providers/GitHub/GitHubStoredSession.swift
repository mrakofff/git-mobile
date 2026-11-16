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
}
