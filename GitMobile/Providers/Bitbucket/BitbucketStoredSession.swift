import CryptoKit
import Foundation

nonisolated enum BitbucketStableID {
    /// Bitbucket identifies users and repositories by UUID only, while
    /// the app needs an Int (`GitLabAccountID.userID`, `Project.id`).
    /// The first 8 bytes of SHA256 over the UUID string, read
    /// big-endian with the sign bit cleared, give a stable non-negative
    /// Int. `hashValue` must never be used here: it is re-seeded per
    /// process and would orphan the stored token (and saved projects).
    static func int(forUUID uuid: String) -> Int {
        let digest = SHA256.hash(data: Data(uuid.utf8))
        let value = digest.prefix(8).reduce(UInt64(0)) {
            ($0 << 8) | UInt64($1)
        }
        return Int(value & 0x7FFF_FFFF_FFFF_FFFF)
    }
}

nonisolated extension BitbucketUser {
    /// The account/Keychain key is `SHA256(siteURL + userID: Int)`, but
    /// Bitbucket only has a UUID: see `BitbucketStableID`.
    static func stableUserID(forUUID uuid: String) -> Int {
        BitbucketStableID.int(forUUID: uuid)
    }

    var stableUserID: Int {
        Self.stableUserID(forUUID: uuid)
    }

    var summary: GitLabUserSummary {
        GitLabUserSummary(
            id: stableUserID,
            username: username ?? nickname ?? "",
            name: displayName ?? "",
            avatarURL: avatarURL
        )
    }
}

/// Bitbucket Cloud account signed in with a scoped API token. There is
/// no refresh and no scope metadata: the token is used as a Bearer
/// credential until Bitbucket rejects it.
nonisolated struct BitbucketStoredSession: Equatable, Sendable {
    static let siteURLString = "https://bitbucket.org"

    let user: GitLabUserSummary
    let token: String

    init(user: BitbucketUser, token: String) {
        self.user = user.summary
        self.token = token
    }

    private init(user: GitLabUserSummary, token: String) {
        self.user = user
        self.token = token
    }

    var authorization: BitbucketAuthorization {
        BitbucketAuthorization(token: token)
    }

    /// The credential store, account index and `AppSession` speak
    /// `GitLabStoredSession`, so the Bitbucket session rides in that
    /// container with `providerID: "bitbucket"` (same shim as GitHub).
    func gitLabStoredSession() throws(GitLabStoredSessionError)
        -> GitLabStoredSession
    {
        let host: GitLabHost
        do {
            host = try GitLabHost(Self.siteURLString)
        } catch {
            throw .unexpectedProvider
        }

        let credential: GitLabCredential
        do {
            credential = try .personalAccessToken(token)
        } catch {
            throw .unexpectedCredential
        }

        return try GitLabStoredSession(
            host: host,
            user: user,
            providerID: BitbucketProvider.manifest.id,
            oauthApplicationID: nil,
            personalAccessTokenMetadata: nil,
            credential: credential
        )
    }

    init(
        from session: GitLabStoredSession
    ) throws(GitLabStoredSessionError) {
        guard session.providerID == BitbucketProvider.manifest.id else {
            throw .unexpectedProvider
        }
        guard case let .personalAccessToken(token) = session
            .credential.authorization
        else {
            throw .unexpectedCredential
        }

        self.init(user: session.user, token: token)
    }
}
