import Foundation
import Testing
@testable import GitMobile

@Suite("Bitbucket stored session")
struct BitbucketStoredSessionTests {
    private static let uuidA = "{11111111-2222-3333-4444-555555555555}"
    private static let uuidB = "{66666666-7777-8888-9999-000000000000}"

    // MARK: - Stable user ID

    @Test("A UUID maps to a fixed Int: first 8 SHA256 bytes, sign bit cleared")
    func userIDIsPinned() {
        // Pinned literals: if these change, every stored Bitbucket
        // account is orphaned in the Keychain. `hashValue` would not
        // survive a process restart.
        #expect(
            BitbucketUser.stableUserID(forUUID: Self.uuidA)
                == 8_154_338_193_227_555_308
        )
        #expect(
            BitbucketUser.stableUserID(forUUID: Self.uuidB)
                == 6_244_482_384_933_570_812
        )
    }

    @Test("The same UUID gives the same Int, different UUIDs differ")
    func userIDIsStableAndDistinct() {
        #expect(
            BitbucketUser.stableUserID(forUUID: Self.uuidA)
                == BitbucketUser.stableUserID(forUUID: Self.uuidA)
        )
        #expect(
            BitbucketUser.stableUserID(forUUID: Self.uuidA)
                != BitbucketUser.stableUserID(forUUID: Self.uuidB)
        )
    }

    @Test("The Int is never negative")
    func userIDHasNoSignBit() {
        for index in 0..<500 {
            #expect(
                BitbucketUser.stableUserID(forUUID: "{uuid-\(index)}") >= 0
            )
        }
    }

    // MARK: - Mapping

    @Test("Maps /user into the neutral user summary")
    func mapsUser() throws {
        let session = BitbucketStoredSession(
            user: try makeUser(),
            token: "bb-secret"
        )

        #expect(
            session.user
                == GitLabUserSummary(
                    id: 8_154_338_193_227_555_308,
                    username: "test-user",
                    name: "Test Person",
                    avatarURL: URL(string: "https://example.com/avatar.png")
                )
        )
    }

    @Test("Falls back to nickname when username is absent")
    func fallsBackToNickname() throws {
        let user = try JSONDecoder().decode(
            BitbucketUser.self,
            from: Data(
                #"{"uuid":"\#(Self.uuidA)","nickname":"nick"}"#.utf8
            )
        )

        #expect(user.summary.username == "nick")
        #expect(user.summary.name == "")
    }

    // MARK: - GitLabStoredSession shim

    @Test("Rides the GitLab container with providerID bitbucket")
    func shimsIntoGitLabStoredSession() throws {
        let session = BitbucketStoredSession(
            user: try makeUser(),
            token: "bb-secret"
        )

        let stored = try session.gitLabStoredSession()

        #expect(stored.providerID == "bitbucket")
        #expect(stored.host.siteURL.absoluteString == "https://bitbucket.org")
        #expect(stored.credentialKind == .personalAccessToken)
        #expect(stored.personalAccessTokenMetadata == nil)
        #expect(try BitbucketStoredSession(from: stored) == session)
    }

    @Test("Refuses a session of another provider")
    func refusesForeignProvider() throws {
        let gitLab = try GitLabStoredSession(
            host: GitLabHost("gitlab.com"),
            user: GitLabUserSummary(
                id: 1,
                username: "u",
                name: "U",
                avatarURL: nil
            ),
            oauthApplicationID: nil,
            personalAccessTokenMetadata: GitLabPersonalAccessTokenMetadata(
                scopes: ["api"],
                expiresOn: nil
            ),
            credential: GitLabCredential.personalAccessToken("t")
        )

        #expect(throws: GitLabStoredSessionError.unexpectedProvider) {
            try BitbucketStoredSession(from: gitLab)
        }
    }

    // MARK: - Persistence

    @Test("Survives a Keychain round trip with providerID bitbucket")
    func keychainRoundTrip() async throws {
        let store = KeychainGitLabCredentialStore(
            service: "com.demo.tests.bitbucket.\(UUID().uuidString)"
        )
        let stored = try BitbucketStoredSession(
            user: try makeUser(),
            token: "bb-secret"
        ).gitLabStoredSession()

        do {
            try await store.save(stored)
            let loaded = try await store.load(
                for: GitLabAccountID(session: stored)
            )

            #expect(loaded == stored)
            #expect(loaded?.providerID == "bitbucket")
            try await store.deleteAll()
        } catch {
            try? await store.deleteAll()
            throw error
        }
    }

    @MainActor
    @Test("A new AppSession restores the bitbucket session")
    func restoresAfterRelaunch() async throws {
        let credentialStore = InMemoryGitLabCredentialStore()
        let indexStore = InMemoryGitLabAccountIndexStore()
        let stored = try BitbucketStoredSession(
            user: try makeUser(),
            token: "bb-secret"
        ).gitLabStoredSession()

        let first = AppSession(
            credentialStore: credentialStore,
            accountIndexStore: indexStore
        )
        try await first.establish(stored)

        let relaunched = AppSession(
            credentialStore: credentialStore,
            accountIndexStore: indexStore
        )
        await relaunched.restore()

        #expect(relaunched.state == .signedIn(stored))
        #expect(relaunched.storedSession?.providerID == "bitbucket")
    }

    private func makeUser() throws -> BitbucketUser {
        try JSONDecoder().decode(
            BitbucketUser.self,
            from: Data(
                #"""
                {
                  "uuid": "\#(Self.uuidA)",
                  "display_name": "Test Person",
                  "nickname": "tester",
                  "username": "test-user",
                  "links": {
                    "avatar": {"href": "https://example.com/avatar.png"}
                  }
                }
                """#.utf8
            )
        )
    }
}
