import Foundation
import Synchronization
import Testing

@testable import GitMobile

// Home dashboard loader: search-based work sections and repository
// lists over synthetic search/user payloads (both need the account
// token; shapes follow the REST docs, titles and repositories
// reference the G3/G4 captured fixtures).

private enum HomeDashboardSupport {
    static let repositoryID = 212_613_049
    static let repositoryPath = "cli/cli"

    static let userJSON = """
{"login":"fixture-user","id":101,"name":"Fixture User","avatar_url":"https://avatars.githubusercontent.com/u/101?v=4"}
"""

    /// `GET /user/repos` / `GET /user/starred` body.
    static let repositoriesJSON = """
[{"id":212613049,"name":"cli","full_name":"cli/cli","private":false,"html_url":"https://github.com/cli/cli","description":"GitHub's official command line tool","stargazers_count":24000,"default_branch":"trunk","has_issues":true,"owner":{"id":59704711,"login":"cli","avatar_url":"https://avatars.githubusercontent.com/u/59704711?v=4"},"pushed_at":"2026-11-22T05:00:00Z","updated_at":"2026-11-22T05:00:00Z","archived":false,"fork":false}]
"""

    static func makeLoader(
        _ transport: GitHubRoutingTransport
    ) -> (
        GitHubHomeDashboardLoader<GitHubRoutingTransport>,
        GitHubRepositoryPathResolver<GitHubRoutingTransport>
    ) {
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport
        )
        let resolver = GitHubRepositoryPathResolver(client: client)
        return (
            GitHubHomeDashboardLoader(
                client: client,
                resolver: resolver
            ),
            resolver
        )
    }

    static func searchBody(
        _ issues: [[String: Any]]
    ) throws -> Data {
        try JSONSerialization.data(
            withJSONObject: [
                "total_count": issues.count,
                "incomplete_results": false,
                "items": issues,
            ] as [String: Any]
        )
    }

    static func searchItem(
        id: Int,
        number: Int,
        title: String,
        isPullRequest: Bool,
        updatedAt: String = "2026-11-21T10:00:00Z"
    ) -> [String: Any] {
        var item: [String: Any] = [
            "id": id,
            "number": number,
            "title": title,
            "state": "open",
            "comments": 0,
            "created_at": "2026-11-20T10:00:00Z",
            "updated_at": updatedAt,
            "html_url": isPullRequest
                ? "https://github.com/cli/cli/pull/\(number)"
                : "https://github.com/cli/cli/issues/\(number)",
            "repository_url":
                "https://api.github.com/repos/cli/cli",
            "user": [
                "login": "fixture-user",
                "id": 101,
                "avatar_url":
                    "https://avatars.githubusercontent.com/u/101?v=4",
                "html_url": "https://github.com/fixture-user",
                "type": "User",
            ],
            "labels": [],
            "assignees": [],
        ]
        if isPullRequest {
            item["pull_request"] = [
                "html_url":
                    "https://github.com/cli/cli/pull/\(number)"
            ]
        }
        return item
    }
}

@Suite("GitHub home dashboard loader")
struct GitHubHomeDashboardLoaderTests {
    @Test("Collects the four sections and the user concurrently")
    func collectsSections() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/search/issues?q=assignee:@me%20is:open%20type:issue&per_page=10":
                    .init(
                        body: try HomeDashboardSupport
                            .searchBody([
                                HomeDashboardSupport
                                    .searchItem(
                                        id: 1,
                                        number: 15126,
                                        title: "brew install gh",
                                        isPullRequest: false
                                    )
                            ])
                    ),
                "/search/issues?q=assignee:@me%20is:open%20type:pr&per_page=10":
                    .init(
                        body: try HomeDashboardSupport
                            .searchBody([
                                HomeDashboardSupport
                                    .searchItem(
                                        id: 2,
                                        number: 15150,
                                        title:
                                            "Add smoke test for extension manager",
                                        isPullRequest: true
                                    )
                            ])
                    ),
                "/search/issues?q=review-requested:@me%20is:open%20type:pr&per_page=10":
                    .init(
                        body: try HomeDashboardSupport
                            .searchBody([])
                    ),
                "/user/repos?per_page=3&sort=pushed":
                    .init(
                        body: Data(
                            HomeDashboardSupport
                                .repositoriesJSON.utf8
                        )
                    ),
                "/user/starred?per_page=3":
                    .init(
                        body: Data(
                            HomeDashboardSupport
                                .repositoriesJSON.utf8
                        )
                    ),
                "/user":
                    .init(
                        body: Data(
                            HomeDashboardSupport.userJSON
                                .utf8
                        )
                    ),
            ]
        )
        let (loader, resolver) =
            HomeDashboardSupport.makeLoader(transport)

        let userBox = Mutex<GitLabAuthenticatedUser?>(nil)
        let sectionsBox = Mutex(
            [HomeDashboardSection: [GitLabHomeWorkItem]]()
        )

        try await loader.load(
            refreshBehavior: .always
        ) { update in
            switch update {
            case let .user(.success(loadedUser)):
                userBox.withLock { $0 = loadedUser }
            case let .section(section, .success(items)):
                sectionsBox.withLock {
                    $0[section] = items
                }
            default:
                break
            }
        }

        #expect(
            userBox.withLock { $0 }?.username
                == "fixture-user"
        )

        let sectionItems = sectionsBox.withLock { $0 }
        let issues = try #require(
            sectionItems[.assignedIssues]
        )
        #expect(issues.count == 1)
        #expect(
            issues[0].title == "brew install gh"
        )
        #expect(
            issues[0].detail == "cli/cli#15126"
        )

        let mergeRequests = try #require(
            sectionItems[.assignedMergeRequests]
        )
        #expect(mergeRequests.count == 1)
        #expect(
            mergeRequests[0].title
                == "Add smoke test for extension manager"
        )

        let recent = try #require(
            sectionItems[.recentProjects]
        )
        #expect(recent.count == 1)
        #expect(
            recent[0].title == "cli/cli"
        )

        let starred = try #require(
            sectionItems[.starredProjects]
        )
        #expect(starred.count == 1)

        // The search payloads carry no repository id; the resolver
        // learns the path back through the reverse map only once a
        // repository response (or the deep-link route) lands.
        #expect(
            transport.requests.count == 6
        )
        _ = resolver
    }

    @Test(
        "A failing section does not cancel the other sections"
    )
    func sectionFailureIsIsolated() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/search/issues?q=assignee:@me%20is:open%20type:issue&per_page=10":
                    // Search rate limit shape: 403 with the
                    // standard body.
                    .init(
                        body: Data(
                            #"{"message":"API rate limit exceeded"}"#
                                .utf8
                        ),
                        statusCode: 403,
                        headers: [
                            "X-RateLimit-Remaining": "0"
                        ]
                    ),
                "/search/issues?q=assignee:@me%20is:open%20type:pr&per_page=10":
                    .init(
                        body: try HomeDashboardSupport
                            .searchBody([])
                    ),
                "/search/issues?q=review-requested:@me%20is:open%20type:pr&per_page=10":
                    .init(
                        body: try HomeDashboardSupport
                            .searchBody([])
                    ),
                "/user/repos?per_page=3&sort=pushed":
                    .init(
                        body: Data(
                            HomeDashboardSupport
                                .repositoriesJSON.utf8
                        )
                    ),
                "/user/starred?per_page=3":
                    .init(
                        body: Data(
                            HomeDashboardSupport
                                .repositoriesJSON.utf8
                        )
                    ),
                "/user":
                    .init(
                        body: Data(
                            HomeDashboardSupport.userJSON
                                .utf8
                        )
                    ),
            ]
        )
        let (loader, _) =
            HomeDashboardSupport.makeLoader(transport)

        let failuresBox = Mutex<[HomeDashboardSection]>([])
        let loadedBox = Mutex<[HomeDashboardSection]>([])

        _ = try? await loader.load(
            refreshBehavior: .always
        ) { update in
            switch update {
            case let .section(section, .success):
                loadedBox.withLock { $0.append(section) }
            case let .section(section, .failure):
                failuresBox.withLock { $0.append(section) }
            default:
                break
            }
        }

        #expect(
            failuresBox.withLock { $0 } == [.assignedIssues]
        )
        #expect(
            loadedBox.withLock { $0 }.contains(.recentProjects)
        )
        #expect(
            loadedBox.withLock { $0 }.contains(.starredProjects)
        )
        #expect(
            loadedBox.withLock { $0 }
                .contains(.assignedMergeRequests)
        )
    }

    @Test("Stable repository id derived from the search path")
    func stableSearchRepositoryID() {
        #expect(
            gitHubSearchRepositoryID(path: "cli/cli")
                == gitHubSearchRepositoryID(path: "cli/cli")
        )
        #expect(
            gitHubSearchRepositoryID(path: "cli/cli")
                != gitHubSearchRepositoryID(path: "o/r")
        )
    }
}
