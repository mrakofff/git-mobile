import Foundation
import Testing
@testable import GitMobile

@Suite("Bitbucket provider scaffold")
struct BitbucketProviderTests {
    @Test("The manifest declares only the repository and commit horizons")
    func manifestHorizons() {
        let manifest = BitbucketProvider.manifest

        #expect(manifest.id == "bitbucket")
        #expect(manifest.horizons == [.repository, .commits])
        #expect(!manifest.supports(.issues))
        #expect(!manifest.supports(.issueWrite))
        #expect(!manifest.supports(.mergeRequests))
        #expect(!manifest.supports(.pipelines))
        #expect(!manifest.supports(.search))
    }

    @Test("Bitbucket hides blame, Star, Home feeds, tools and code search")
    func unservedSurfacesAreGated() {
        let manifest = BitbucketProvider.manifest

        for horizon: ProviderHorizon in [
            .blame, .starring, .projectTools, .homeMergeRequests,
            .todos, .homePipelines, .search,
        ] {
            #expect(!manifest.supports(horizon))
        }
    }

    @Test("GitLab serves every gated surface; GitHub has no blame")
    func otherProvidersKeepTheirSurfaces() {
        for horizon in ProviderHorizon.allCases {
            #expect(GitLabProvider.manifest.supports(horizon))
        }
        #expect(!GitHubProvider.manifest.supports(.blame))
        #expect(GitHubProvider.manifest.supports(.starring))
        #expect(GitHubProvider.manifest.supports(.projectTools))
        #expect(GitHubProvider.manifest.supports(.search))
    }

    @Test("A bitbucket session resolves its own manifest, not GitLab's")
    func manifestIsKnown() {
        #expect(
            KnownProviders.manifest(forID: "bitbucket")
                == BitbucketProvider.manifest
        )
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
            try await providers.repositoryLoader.loadBlame(
                projectID: 1,
                ref: "main",
                path: "a.txt"
            )
        }
        await #expect(throws: unavailable) {
            try await providers.commitLoader.loadCommitDiff(
                at: CommitDiffRoute(projectID: 1, commitSHA: "abc")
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
