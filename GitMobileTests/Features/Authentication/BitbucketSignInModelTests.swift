import Foundation
import Testing
@testable import GitMobile

@Suite("Bitbucket sign-in model")
@MainActor
struct BitbucketSignInModelTests {
    @Test("Signs in and establishes a bitbucket session")
    func signsIn() async throws {
        let store = InMemoryGitLabCredentialStore()
        let appSession = AppSession(credentialStore: store)
        let model = BitbucketSignInModel(
            authenticator: StubAuthenticator(
                outcome: .success(try makeSession())
            ),
            appSession: appSession
        )
        model.token = "bb-secret"
        #expect(model.canSubmit)

        await model.signIn()

        #expect(model.failure == nil)
        #expect(model.token.isEmpty)
        #expect(appSession.storedSession?.providerID == "bitbucket")
        #expect(appSession.storedSession?.host.siteURL.host == "bitbucket.org")
    }

    @Test("Shows the authenticator error and signs nobody in")
    func showsFailure() async throws {
        let appSession = AppSession(
            credentialStore: InMemoryGitLabCredentialStore()
        )
        let model = BitbucketSignInModel(
            authenticator: StubAuthenticator(
                outcome: .failure(.missingScopes(["read:user:bitbucket"]))
            ),
            appSession: appSession
        )
        model.token = "bb-secret"

        await model.signIn()

        #expect(
            model.failure
                == .authentication(.missingScopes(["read:user:bitbucket"]))
        )
        #expect(
            model.failure?.description.contains("read:user:bitbucket") == true
        )
        #expect(appSession.storedSession == nil)

        model.token = "bb-secret-2"
        #expect(model.failure == nil)
    }

    @Test("A blank token cannot be submitted")
    func blankTokenCannotSubmit() {
        let model = BitbucketSignInModel(
            authenticator: StubAuthenticator(
                outcome: .failure(.emptyToken)
            ),
            appSession: AppSession(
                credentialStore: InMemoryGitLabCredentialStore()
            )
        )
        model.token = "  \n"

        #expect(!model.canSubmit)
    }

    private func makeSession() throws -> BitbucketStoredSession {
        BitbucketStoredSession(
            user: try JSONDecoder().decode(
                BitbucketUser.self,
                from: Data(
                    #"{"uuid":"{11111111-2222-3333-4444-555555555555}","username":"test-user"}"#
                        .utf8
                )
            ),
            token: "bb-secret"
        )
    }

    private struct StubAuthenticator:
        BitbucketPersonalAccessTokenAuthenticating
    {
        let outcome: Result<BitbucketStoredSession, BitbucketSignInError>

        func authenticate(
            token: String
        ) async throws(BitbucketSignInError) -> BitbucketStoredSession {
            try outcome.get()
        }
    }
}
