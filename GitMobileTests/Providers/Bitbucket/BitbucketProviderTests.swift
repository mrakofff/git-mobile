import Foundation
import Testing
@testable import GitMobile

@Suite("Bitbucket provider scaffold")
struct BitbucketProviderTests {
    @Test("The manifest declares no horizons")
    func manifestHasNoHorizons() {
        let manifest = BitbucketProvider.manifest

        #expect(manifest.id == "bitbucket")
        #expect(manifest.horizons.isEmpty)
        for horizon in ProviderHorizon.allCases {
            #expect(!manifest.supports(horizon))
        }
    }

    @Test("Unimplemented verticals answer unavailable")
    func verticalsAreUnavailable() async throws {
        let providers = try BitbucketProvider(
            session: BitbucketStoredSession(
                user: JSONDecoder().decode(
                    BitbucketUser.self,
                    from: Data(
                        #"{"uuid":"{11111111-2222-3333-4444-555555555555}"}"#
                            .utf8
                    )
                ),
                token: "bb-secret"
            )
        ).providers
        let unavailable = ProviderError.api(.notFound)

        await #expect(throws: unavailable) {
            try await providers.repositoryLoader.loadBranch(
                projectID: 1,
                name: "main"
            )
        }
        await #expect(throws: unavailable) {
            try await providers.commitLoader.loadCommitsPage(
                projectID: 1,
                refName: nil,
                path: nil,
                all: false,
                after: nil
            )
        }
        await #expect(throws: unavailable) {
            try await providers.issueLoader.loadIssue(
                at: GitLabIssueRoute(projectID: 1, issueIID: 1)
            )
        }
    }

    @MainActor
    @Test("makeProvider serves a bitbucket session with BitbucketProvider")
    func makeProviderPicksBitbucket() throws {
        let session = try BitbucketStoredSession(
            user: JSONDecoder().decode(
                BitbucketUser.self,
                from: Data(
                    #"{"uuid":"{11111111-2222-3333-4444-555555555555}"}"#
                        .utf8
                )
            ),
            token: "bb-secret"
        ).gitLabStoredSession()

        let provider = SignedInShellView.makeProvider(
            session: session,
            appSession: AppSession(
                credentialStore: InMemoryGitLabCredentialStore()
            ),
            todoNotificationManager: GitLabTodoNotificationManager()
        )

        #expect(provider is BitbucketProvider)
        #expect(provider.manifest.id == "bitbucket")
    }
}
