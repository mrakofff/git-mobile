import Foundation
import Testing

@testable import GitMobile

// Global search adapter: GitHub /search/repositories, /search/issues
// (issues and pull requests split by the type qualifier) and
// /search/users onto the GitLab-shaped search results. Fixtures are
// the read-only `gh api` captures in `GitHubSearchFixtures`.

private enum SearchSupport {
    static func makeLoader(
        _ transport: GitHubRoutingTransport
    ) -> (
        GitHubSearchLoader<GitHubRoutingTransport>,
        GitHubRepositoryPathResolver<GitHubRoutingTransport>
    ) {
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken(
                "pat-secret"
            ),
            transport: transport
        )
        let resolver = GitHubRepositoryPathResolver(
            client: client
        )
        return (
            GitHubSearchLoader(
                client: client,
                resolver: resolver
            ),
            resolver
        )
    }
}

/// The routing transport is shared; these tests only add a mirror
/// suite so search failures surface near the loader.
@Suite("GitHub search loader")
struct GitHubSearchLoaderTests {
    @Test("Repository scope maps the captured /search/repositories body")
    func loadsProjects() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/search/repositories?q=glab&per_page=20":
                    .init(
                        body: Data(
                            GitHubSearchFixtures
                                .repositoriesJSON
                                .utf8
                        )
                    )
            ]
        )
        let (loader, _) = SearchSupport.makeLoader(
            transport
        )

        let page = try await loader.loadPage(
            scope: .projects,
            query: "glab",
            after: nil
        )

        #expect(page.totalCount == 5002)
        let project = try #require(
            page.results.first
        )
        guard
            case let .project(result) = project
        else {
            Issue.record("Expected a project result")
            return
        }
        #expect(result.name == "glab")
        #expect(
            result.pathWithNamespace
                == "profclems/glab"
        )
        #expect(
            project.nativeRoute
                == .project(
                    GitLabProjectRoute(
                        pathWithNamespace:
                            "profclems/glab"
                    )
                )
        )
        #expect(page.nextPageURL == nil)
    }

    @Test("Issue scope keeps issues only, with the qualifier appended")
    func loadsIssues() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/search/issues?q=brew%20install%20gh%20type:issue&per_page=20":
                    .init(
                        body: Data(
                            GitHubSearchFixtures.issuesJSON
                                .utf8
                        )
                    )
            ]
        )
        let (loader, _) = SearchSupport.makeLoader(
            transport
        )

        let page = try await loader.loadPage(
            scope: .issues,
            query: "brew install gh",
            after: nil
        )

        #expect(page.totalCount == 6755)
        let issue = try #require(page.results.first)
        guard
            case let .issue(result) = issue
        else {
            Issue.record("Expected an issue result")
            return
        }
        #expect(result.title == "brew install gh")
        #expect(result.state == "closed")
        #expect(
            issue.nativeRoute
                == .issue(
                    GitLabIssueRoute(
                        projectID:
                            gitHubSearchRepositoryID(
                                path: "cli/cli"
                            ),
                        issueIID: 15126
                    )
                )
        )
    }

    @Test("Merge request scope keeps pull requests only")
    func loadsPullRequests() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/search/issues?q=config%20documentation%20type:pr&per_page=20":
                    .init(
                        body: Data(
                            GitHubSearchFixtures
                                .pullRequestsJSON
                                .utf8
                        )
                    )
            ]
        )
        let (loader, _) = SearchSupport.makeLoader(
            transport
        )

        let page = try await loader.loadPage(
            scope: .mergeRequests,
            query: "config documentation",
            after: nil
        )

        #expect(page.totalCount == 4841)
        guard
            case let .mergeRequest(result) =
            try #require(page.results.first)
        else {
            Issue.record(
                "Expected a merge request result"
            )
            return
        }
        #expect(
            result.title
                == "Add owner information to config documentation"
        )
        #expect(result.iid == 15128)
    }

    @Test("User scope maps the search users shape onto GitLabAPIUser")
    func loadsUsers() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/search/users?q=torvalds&per_page=20":
                    .init(
                        body: Data(
                            GitHubSearchFixtures.usersJSON
                                .utf8
                        )
                    )
            ]
        )
        let (loader, _) = SearchSupport.makeLoader(
            transport
        )

        let page = try await loader.loadPage(
            scope: .users,
            query: "torvalds",
            after: nil
        )

        #expect(page.totalCount == 476)
        guard
            case let .user(user) =
            try #require(page.results.first)
        else {
            Issue.record("Expected a user result")
            return
        }
        #expect(user.username == "torvalds")
        #expect(user.id == 1_024_025)
    }

    @Test("Search API rate limiting surfaces as the rate-limit error")
    func surfacesRateLimit() async {
        let transport = GitHubRoutingTransport(
            routes: [
                "/search/repositories?q=glab&per_page=20":
                    .init(
                        body: Data(
                            #"{"message":"API rate limit exceeded"}"#
                                .utf8
                        ),
                        statusCode: 403,
                        headers: [
                            "X-RateLimit-Remaining": "0"
                        ]
                    )
            ]
        )
        let (loader, _) = SearchSupport.makeLoader(
            transport
        )

        do {
            _ = try await loader.loadPage(
                scope: .projects,
                query: "glab",
                after: nil
            )
            Issue.record(
                "Expected the rate limit error"
            )
        } catch {
            #expect(
                error == .api(
                    .rateLimited(retryAfterSeconds: nil)
                )
            )
        }
    }

    @Test("The Link header's next page loads results beyond the first page")
    func followsNextPage() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/search/repositories?q=glab&per_page=20":
                    .init(
                        body: Data(
                            GitHubSearchFixtures
                                .repositoriesJSON
                                .utf8
                        ),
                        headers: [
                            "Link":
                                #"<https://api.github.com/search/repositories?q=glab&per_page=20&page=2>; rel="next""#
                        ]
                    ),
                "/search/repositories?q=glab&per_page=20&page=2":
                    .init(
                        body: Data(
                            #"{"total_count": 5002, "incomplete_results": false, "items": []}"#
                                .utf8
                        )
                    ),
            ]
        )
        let (loader, _) = SearchSupport.makeLoader(
            transport
        )

        let firstPage = try await loader.loadPage(
            scope: .projects,
            query: "glab",
            after: nil
        )
        let nextPageURL = try #require(
            firstPage.nextPageURL
        )

        let secondPage = try await loader.loadPage(
            scope: .projects,
            query: "glab",
            after: nextPageURL
        )
        #expect(
            secondPage.nextPageURL == nil
        )
        #expect(secondPage.results.isEmpty)
        #expect(
            secondPage.totalCount == 5002
        )
        #expect(
            transport.requests.count == 2
        )
    }
}
