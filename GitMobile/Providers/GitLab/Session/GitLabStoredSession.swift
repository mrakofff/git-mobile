import Foundation

nonisolated struct GitLabUserSummary: Codable, Equatable, Sendable {
    let id: Int
    let username: String
    let name: String
    let avatarURL: URL?

    var displayName: String {
        let normalizedName = name.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if !normalizedName.isEmpty {
            return normalizedName
        }

        let normalizedUsername = username.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return normalizedUsername.isEmpty ? "GitLab user" : normalizedUsername
    }

    var avatarInitial: String {
        displayName.first.map { String($0).uppercased() } ?? "?"
    }
}

nonisolated enum GitLabStoredSessionError:
    Error,
    Equatable,
    Sendable,
    CustomStringConvertible
{
    case missingOAuthApplicationID
    case unexpectedOAuthApplicationID
    case missingPersonalAccessTokenMetadata
    case unexpectedPersonalAccessTokenMetadata
    case insufficientPersonalAccessTokenScope
    case unknownProvider
    case unexpectedProvider
    case unexpectedCredential

    var description: String {
        switch self {
        case .missingOAuthApplicationID:
            "An OAuth session requires the GitLab host's application ID."
        case .unexpectedOAuthApplicationID:
            "A personal access token session cannot include an OAuth application ID."
        case .missingPersonalAccessTokenMetadata:
            "A personal access token session requires its scope and expiry metadata."
        case .unexpectedPersonalAccessTokenMetadata:
            "An OAuth session cannot include personal access token metadata."
        case .insufficientPersonalAccessTokenScope:
            "A personal access token session requires the api or read_api scope."
        case .unknownProvider:
            "The session names a provider that is not registered."
        case .unexpectedProvider:
            "The session belongs to a different provider than expected."
        case .unexpectedCredential:
            "The session credential kind does not match the provider."
        }
    }
}

nonisolated struct GitLabStoredSession:
    Codable,
    Equatable,
    Sendable,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    private enum CodingKeys: String, CodingKey {
        case host
        case user
        case providerID
        case oauthApplicationID
        case personalAccessTokenMetadata
        case credential
    }

    /// Identifies the provider that serves the session. Defaults to
    /// GitLab so sessions persisted before the provider seam existed
    /// keep restoring (decodeIfPresent, not a required key).
    static let defaultProviderID = "gitlab"

    let host: GitLabHost
    let user: GitLabUserSummary
    let providerID: String
    let oauthApplicationID: String?
    let personalAccessTokenMetadata: GitLabPersonalAccessTokenMetadata?
    let credential: GitLabCredential

    var credentialKind: GitLabCredentialKind {
        credential.kind
    }

    var oauthExpiresAt: Date? {
        credential.oauthExpiresAt
    }

    var canRefreshOAuth: Bool {
        credential.canRefreshOAuth
    }

    var apiAccess: GitLabAPIAccess {
        personalAccessTokenMetadata?.apiAccess ?? .readWrite
    }

    var personalAccessTokenExpiresOn: String? {
        personalAccessTokenMetadata?.expiresOn
    }

    var description: String {
        "GitLabStoredSession(provider: \(providerID), "
            + "host: \(host.siteURL.absoluteString), "
            + "username: \(user.username), "
            + "oauthApplicationID: \(oauthApplicationID ?? "none"), "
            + "apiAccess: \(apiAccess.rawValue), "
            + "credential: \(credential))"
    }

    var debugDescription: String {
        description
    }

    init(
        host: GitLabHost,
        user: GitLabUserSummary,
        providerID: String = Self.defaultProviderID,
        oauthApplicationID: String?,
        personalAccessTokenMetadata: GitLabPersonalAccessTokenMetadata?,
        credential: GitLabCredential
    ) throws(GitLabStoredSessionError) {
        let normalizedProviderID = providerID.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        // SPIKE: the provider seam is verified with a second provider
        // ("github") while every capability still speaks GitLab wire
        // types; replacing this marker with a real provider split is
        // Phase B/C work.
        guard
            normalizedProviderID == Self.defaultProviderID
                || normalizedProviderID == GitHubProvider.manifest.id
                || normalizedProviderID == BitbucketProvider.manifest.id
        else {
            throw .unknownProvider
        }

        let normalizedApplicationID = oauthApplicationID?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        switch credential.kind {
        case .oauth:
            guard let normalizedApplicationID, !normalizedApplicationID.isEmpty else {
                throw .missingOAuthApplicationID
            }
            guard personalAccessTokenMetadata == nil else {
                throw .unexpectedPersonalAccessTokenMetadata
            }
            self.oauthApplicationID = normalizedApplicationID
        case .personalAccessToken:
            guard normalizedApplicationID == nil else {
                throw .unexpectedOAuthApplicationID
            }
            // SPIKE: GitHub exposes no token-metadata endpoint, so its
            // sessions carry a PAT without scope/expiry metadata; the
            // GitLab metadata contract only binds GitLab sessions.
            if normalizedProviderID == Self.defaultProviderID {
                guard let personalAccessTokenMetadata else {
                    throw .missingPersonalAccessTokenMetadata
                }
                guard personalAccessTokenMetadata.supportsReadWriteScopes else {
                    throw .insufficientPersonalAccessTokenScope
                }
            }
            self.oauthApplicationID = nil
        }

        self.host = host
        self.user = user
        self.providerID = normalizedProviderID
        self.personalAccessTokenMetadata = personalAccessTokenMetadata
        self.credential = credential
    }

    func replacingOAuthCredential(
        _ credential: GitLabCredential
    ) throws(GitLabStoredSessionError) -> Self {
        try Self(
            host: host,
            user: user,
            providerID: providerID,
            oauthApplicationID: oauthApplicationID,
            personalAccessTokenMetadata: personalAccessTokenMetadata,
            credential: credential
        )
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let host = try container.decode(GitLabHost.self, forKey: .host)
        let user = try container.decode(GitLabUserSummary.self, forKey: .user)
        let providerID = try container.decodeIfPresent(
            String.self,
            forKey: .providerID
        ) ?? Self.defaultProviderID
        let oauthApplicationID = try container.decodeIfPresent(
            String.self,
            forKey: .oauthApplicationID
        )
        let personalAccessTokenMetadata = try container.decodeIfPresent(
            GitLabPersonalAccessTokenMetadata.self,
            forKey: .personalAccessTokenMetadata
        )
        let credential = try container.decode(
            GitLabCredential.self,
            forKey: .credential
        )

        do {
            try self.init(
                host: host,
                user: user,
                providerID: providerID,
                oauthApplicationID: oauthApplicationID,
                personalAccessTokenMetadata: personalAccessTokenMetadata,
                credential: credential
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .credential,
                in: container,
                debugDescription: error.description
            )
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(host, forKey: .host)
        try container.encode(user, forKey: .user)
        try container.encode(providerID, forKey: .providerID)
        try container.encodeIfPresent(
            oauthApplicationID,
            forKey: .oauthApplicationID
        )
        try container.encodeIfPresent(
            personalAccessTokenMetadata,
            forKey: .personalAccessTokenMetadata
        )
        try container.encode(credential, forKey: .credential)
    }
}
