import Foundation
import Testing

@testable import GitMobile

// MARK: - Support

private enum IssuesSupport {
    static let projectID = GitHubIssuesFixtures.repositoryID
    static let fullPath = GitHubIssuesFixtures.repositoryPath
    static let base = "/repos/cli/cli"

    typealias Transport = GitHubRoutingTransport

    static func makeAdapters(
        _ transport: GitHubRoutingTransport
    ) -> (
        issues: GitHubIssueLoaderAdapter<Transport>,
        discussions: GitHubDiscussionLoaderAdapter<Transport>,
        overview: GitHubProjectOverviewAdapter<Transport>,
        reactions: GitHubReactionRollupStore
    ) {
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport
        )
        let resolver = GitHubRepositoryPathResolver(client: client)
        resolver.remember(
            repositoryID: projectID,
            fullPath: fullPath
        )
        let reactions = GitHubReactionRollupStore()
        return (
            GitHubIssueLoaderAdapter(
                client: client,
                resolver: resolver,
                reactions: reactions
            ),
            GitHubDiscussionLoaderAdapter(
                client: client,
                resolver: resolver,
                reactions: reactions
            ),
            GitHubProjectOverviewAdapter(
                client: client,
                resolver: resolver
            ),
            reactions
        )
    }

    static func decodeIssues(
        _ json: String
    ) throws -> [GitHubIssue] {
        try JSONDecoder.withGitHubDates().decode(
            [GitHubIssue].self,
            from: Data(json.utf8)
        )
    }

    static func issue(
        _ number: Int,
        in json: String
    ) throws -> GitHubIssue {
        let issues = try decodeIssues(json)
        return try #require(issues.first { $0.number == number })
    }

    /// One raw item of a captured list, re-serialized as a detail body.
    static func rawItem(
        _ number: Int,
        in json: String
    ) throws -> Data {
        let items = try JSONSerialization.jsonObject(
            with: Data(json.utf8)
        ) as? [[String: Any]]
        let item = items?.first { $0["number"] as? Int == number }
        return try JSONSerialization.data(
            withJSONObject: try #require(item)
        )
    }

    static func listKey(state: String) -> String {
        "\(base)/issues?state=\(state)&sort=updated"
            + "&direction=desc&per_page=30"
    }

    static func route(_ number: Int) -> GitLabIssueRoute {
        GitLabIssueRoute(projectID: projectID, issueIID: number)
    }
}

// MARK: - Wire models

@Suite("GitHub issue wire models")
struct GitHubIssueWireModelTests {
    @Test("Decodes a real closed issue: state_reason, labels, assignees, reactions")
    func decodesClosedCompleted() throws {
        let issue = try IssuesSupport.issue(
            GitHubIssuesFixtures.closedCompletedNumber,
            in: GitHubIssuesFixtures.closedListJSON
        )

        #expect(issue.state == "closed")
        #expect(issue.stateReason == "completed")
        #expect(issue.labels.map(\.name).contains("bug"))
        #expect(issue.labels.first?.color == "d73a4a")
        #expect(issue.assignees.count == 2)
        #expect(issue.assignees.first?.login == "babakks")
        #expect(issue.user?.avatarURL != nil)
        #expect(issue.closedAt != nil)
        #expect(issue.comments == 4)
        #expect(issue.reactions?.totalCount == 1)
        #expect(issue.authorAssociation == "NONE")
        #expect(!issue.isPullRequest)
    }

    @Test("Marks pull requests by the pull_request key")
    func marksPullRequests() throws {
        let open = try IssuesSupport.decodeIssues(
            GitHubIssuesFixtures.openListJSON
        )
        #expect(
            open.filter(\.isPullRequest).map(\.number)
                == [GitHubIssuesFixtures.openPullRequestNumber]
        )
        let closed = try IssuesSupport.decodeIssues(
            GitHubIssuesFixtures.closedListJSON
        )
        #expect(
            closed.filter(\.isPullRequest).map(\.number)
                == [GitHubIssuesFixtures.pullRequestNumber]
        )
    }

    @Test("Reaction roll-up keeps non-zero counters per content")
    func decodesReactionRollup() throws {
        let issue = try IssuesSupport.issue(
            GitHubIssuesFixtures.openIssueNumber,
            in: GitHubIssuesFixtures.openListJSON
        )
        let rollup = try #require(issue.reactions)

        #expect(rollup.totalCount == 3)
        #expect(rollup.counts.values.reduce(0, +) == 3)
        #expect(!rollup.counts.keys.contains("rocket"))
    }

    @Test("Decodes a milestone and tolerates unknown fields")
    func decodesMilestone() throws {
        let issue = try JSONDecoder.withGitHubDates().decode(
            GitHubIssue.self,
            from: Data(GitHubIssuesFixtures.milestoneIssueJSON.utf8)
        )
        let milestone = try #require(issue.milestone)

        #expect(milestone.title == "Unreleased")
        #expect(milestone.state == "open")
        #expect(milestone.dueOn != nil)

        let mapped = GitLabIssueMilestone(milestone)
        #expect(mapped.state == "active")
        #expect(mapped.dueDate == "2099-12-31")
    }

    @Test("A label may be a bare string and a null user falls back to ghost")
    func toleratesOlderShapes() throws {
        let json = """
        {"id": 1, "number": 7, "title": "T", "state": "open",
         "user": null, "labels": ["bug", {"name": "ui"}],
         "assignees": null, "comments": 0,
         "created_at": "2026-11-01T10:00:00Z",
         "updated_at": "2026-11-01T10:00:00Z", "future_field": [1]}
        """
        let issue = try JSONDecoder.withGitHubDates().decode(
            GitHubIssue.self,
            from: Data(json.utf8)
        )

        #expect(issue.user == nil)
        #expect(issue.labels.map(\.name) == ["bug", "ui"])
        #expect(issue.assignees.isEmpty)

        let mapped = GitLabIssue(
            issue,
            projectID: 1,
            repositoryPath: "o/r"
        )
        #expect(mapped.author.username == "ghost")
    }
}

// MARK: - Mapping

@Suite("GitHub issue mapping")
struct GitHubIssueMappingTests {
    private func mapped(
        _ number: Int,
        in json: String
    ) throws -> GitLabIssue {
        GitLabIssue(
            try IssuesSupport.issue(number, in: json),
            projectID: IssuesSupport.projectID,
            repositoryPath: IssuesSupport.fullPath
        )
    }

    @Test("Open issues map to the opened state and keep their fields")
    func mapsOpenIssue() throws {
        let issue = try mapped(
            GitHubIssuesFixtures.openIssueNumber,
            in: GitHubIssuesFixtures.openListJSON
        )

        #expect(issue.state == "opened")
        #expect(issue.stateKind == .opened)
        #expect(issue.iid == GitHubIssuesFixtures.openIssueNumber)
        #expect(issue.projectID == IssuesSupport.projectID)
        #expect(issue.references.short == "#15113")
        #expect(issue.references.full == "cli/cli#15113")
        #expect(issue.userNotesCount == 5)
        #expect(!issue.confidential)
        #expect(issue.webURL?.host() == "github.com")
        #expect(issue.stateReason == nil)
        #expect(issue.stateTitle == "Opened")
        #expect(issue.route == IssuesSupport.route(15113))
    }

    @Test("state_reason shapes the closed title")
    func mapsStateReason() throws {
        let completed = try mapped(
            GitHubIssuesFixtures.closedCompletedNumber,
            in: GitHubIssuesFixtures.closedListJSON
        )
        #expect(completed.stateKind == .closed)
        #expect(completed.stateReason == .completed)
        #expect(completed.stateTitle == "Completed")

        let notPlanned = try mapped(
            GitHubIssuesFixtures.closedNotPlannedNumber,
            in: GitHubIssuesFixtures.closedListJSON
        )
        #expect(notPlanned.stateKind == .closed)
        #expect(notPlanned.stateReason == .notPlanned)
        #expect(notPlanned.stateTitle == "Not planned")
    }

    @Test("Reopened issues are open with a Reopened title")
    func mapsReopened() {
        let reopened = GitLabIssue(
            GitHubIssue(
                id: 1,
                number: 9,
                title: "T",
                state: "open",
                stateReason: "reopened",
                createdAt: .now,
                updatedAt: .now
            ),
            projectID: 1,
            repositoryPath: "o/r"
        )
        #expect(reopened.stateKind == .opened)
        #expect(reopened.stateTitle == "Reopened")
    }

    @Test("Unknown states and reasons degrade instead of failing")
    func mapsUnknown() {
        let issue = GitLabIssue(
            GitHubIssue(
                id: 1,
                number: 9,
                title: "T",
                state: "archived",
                stateReason: "brand_new",
                createdAt: .now,
                updatedAt: .now
            ),
            projectID: 1,
            repositoryPath: "o/r"
        )
        #expect(issue.stateKind == .unknown)
        #expect(issue.stateReason == nil)
        #expect(issue.stateTitle == "Archived")
    }

    @Test("Project mapping switches the tile off when issues are disabled")
    func mapsIssuesDisabled() throws {
        func project(hasIssues: String) throws -> Project {
            let json = """
            {"id": 5, "name": "r", "full_name": "o/r",
             "owner": {"id": 1, "login": "o"}\(hasIssues),
             "open_issues_count": 99}
            """
            return Project(
                try JSONDecoder.withGitHubDates().decode(
                    GitHubRepository.self,
                    from: Data(json.utf8)
                )
            )
        }

        let off = try project(hasIssues: #", "has_issues": false"#)
        #expect(off.issuesAccessLevel?.isDisabled == true)

        let on = try project(hasIssues: #", "has_issues": true"#)
        #expect(on.issuesAccessLevel?.isDisabled != true)
        // The payload counter includes pull requests: never shown.
        #expect(on.openIssuesCount == nil)

        let unknown = try project(hasIssues: "")
        #expect(unknown.issuesAccessLevel?.isDisabled != true)
    }

    @Test("The sign-in user decodes its avatar_url")
    func decodesUserAvatar() throws {
        let user = try JSONDecoder().decode(
            GitHubUserSummary.self,
            from: Data(
                #"{"id":1,"login":"octocat","avatar_url":"https://avatars.githubusercontent.com/u/1"}"#
                    .utf8
            )
        )
        #expect(user.avatarURL?.host() == "avatars.githubusercontent.com")
    }
}

// MARK: - Markdown body

@Suite("GitHub markdown body")
struct GitHubMarkdownBodyTests {
    @Test("Raw img tags become Markdown images; the real issue's body")
    func rewritesImageTag() throws {
        let issue = try IssuesSupport.issue(
            GitHubIssuesFixtures.imageIssueNumber,
            in: GitHubIssuesFixtures.closedListJSON
        )
        let body = try #require(
            GitHubMarkdownBody.normalized(issue.body)
        )

        #expect(!body.contains("<img"))
        #expect(
            body.contains(
                "![Image](https://github.com/user-attachments/assets/29698ef3-213d-4bd0-82fc-640a6ef1ae9e)"
            )
        )
    }

    @Test("Code fences, non-HTTPS sources and plain text stay as they are")
    func leavesOtherContent() {
        let fenced = "```html\n<img src=\"https://a.example/x.png\">\n```"
        #expect(GitHubMarkdownBody.normalized(fenced) == fenced)

        let insecure = "<img src=\"http://a.example/x.png\" alt=\"x\">"
        #expect(GitHubMarkdownBody.normalized(insecure) == insecure)

        #expect(GitHubMarkdownBody.normalized(nil) == nil)
        #expect(GitHubMarkdownBody.normalized("no images") == "no images")
    }

    @Test("Brackets and parentheses cannot break out of the image syntax")
    func escapesDestination() {
        let result = GitHubMarkdownBody.normalized(
            "<IMG alt='a]b' src='https://a.example/x (1).png'/>"
        )
        #expect(result == "![ab](https://a.example/x%20%281%29.png)")
    }
}

// MARK: - Issue list and detail

@Suite("GitHub issue loader")
struct GitHubIssueLoaderTests {
    @Test("Lists open issues, drops pull requests and sends the documented query")
    func listsOpenWithoutPullRequests() async throws {
        let transport = GitHubRoutingTransport(routes: [
            IssuesSupport.listKey(state: "open"): .init(
                body: Data(GitHubIssuesFixtures.openListJSON.utf8)
            )
        ])
        let adapters = IssuesSupport.makeAdapters(transport)

        let page = try await adapters.issues.loadProjectIssuesPage(
            projectID: IssuesSupport.projectID,
            state: .opened,
            after: nil
        )

        #expect(page.items.map(\.iid) == [15113, 15092])
        #expect(page.nextPageURL == nil)
        let request = try #require(transport.requests.first)
        #expect(
            request.value(forHTTPHeaderField: "Authorization")
                == "Bearer pat-secret"
        )
        #expect(
            request.value(forHTTPHeaderField: "Accept")
                == "application/vnd.github+json"
        )
    }

    @Test("Closed state asks for closed issues and keeps reasons")
    func listsClosed() async throws {
        let transport = GitHubRoutingTransport(routes: [
            IssuesSupport.listKey(state: "closed"): .init(
                body: Data(GitHubIssuesFixtures.closedListJSON.utf8)
            )
        ])
        let adapters = IssuesSupport.makeAdapters(transport)

        let page = try await adapters.issues.loadProjectIssuesPage(
            projectID: IssuesSupport.projectID,
            state: .closed,
            after: nil
        )

        #expect(page.items.map(\.iid) == [15019, 15061, 14817])
        #expect(
            page.items.map(\.stateReason)
                == [.completed, .notPlanned, .notPlanned]
        )
        #expect(page.items.allSatisfy { $0.stateKind == .closed })
    }

    @Test("Follows the Link header for the next page")
    func paginates() async throws {
        let next =
            "https://api.github.com/repositories/\(IssuesSupport.projectID)/issues?state=open&page=2"
        let transport = GitHubRoutingTransport(routes: [
            IssuesSupport.listKey(state: "open"): .init(
                body: Data(GitHubIssuesFixtures.openListJSON.utf8),
                headers: ["Link": "<\(next)>; rel=\"next\""]
            ),
            "/repositories/\(IssuesSupport.projectID)/issues?state=open&page=2":
                .init(body: Data("[]".utf8)),
        ])
        let adapters = IssuesSupport.makeAdapters(transport)

        let first = try await adapters.issues.loadProjectIssuesPage(
            projectID: IssuesSupport.projectID,
            state: .opened,
            after: nil
        )
        let continuation = try #require(first.nextPageURL)
        let second = try await adapters.issues.loadProjectIssuesPage(
            projectID: IssuesSupport.projectID,
            state: .opened,
            after: continuation
        )

        #expect(second.items.isEmpty)
        #expect(second.nextPageURL == nil)
    }

    @Test("A page made only of pull requests is skipped, not shown empty")
    func skipsAllPullRequestPages() async throws {
        let item = try IssuesSupport.rawItem(
            GitHubIssuesFixtures.openPullRequestNumber,
            in: GitHubIssuesFixtures.openListJSON
        )
        let onlyPullRequest = Data("[".utf8) + item + Data("]".utf8)
        let next =
            "https://api.github.com/repositories/\(IssuesSupport.projectID)/issues?state=open&page=2"
        let transport = GitHubRoutingTransport(routes: [
            IssuesSupport.listKey(state: "open"): .init(
                body: onlyPullRequest,
                headers: ["Link": "<\(next)>; rel=\"next\""]
            ),
            "/repositories/\(IssuesSupport.projectID)/issues?state=open&page=2":
                .init(
                    body: Data(GitHubIssuesFixtures.openListJSON.utf8)
                ),
        ])
        let adapters = IssuesSupport.makeAdapters(transport)

        let page = try await adapters.issues.loadProjectIssuesPage(
            projectID: IssuesSupport.projectID,
            state: .opened,
            after: nil
        )

        #expect(page.items.map(\.iid) == [15113, 15092])
        #expect(transport.requests.count == 2)
    }

    @Test("Pagination links to another host are rejected")
    func rejectsForeignNextURL() async throws {
        let adapters = IssuesSupport.makeAdapters(
            GitHubRoutingTransport(routes: [:])
        )

        await #expect(throws: ProviderError.self) {
            _ = try await adapters.issues.loadProjectIssuesPage(
                projectID: IssuesSupport.projectID,
                state: .opened,
                after: URL(string: "https://evil.example/issues?page=2")
            )
        }
    }

    @Test("Detail maps one issue and remembers its reaction counters")
    func loadsDetail() async throws {
        let issue = try IssuesSupport.issue(
            GitHubIssuesFixtures.openIssueNumber,
            in: GitHubIssuesFixtures.openListJSON
        )
        let json = try IssuesSupport.rawItem(
            issue.number,
            in: GitHubIssuesFixtures.openListJSON
        )
        let transport = GitHubRoutingTransport(routes: [
            "\(IssuesSupport.base)/issues/15113": .init(body: json)
        ])
        let adapters = IssuesSupport.makeAdapters(transport)

        let loaded = try await adapters.issues.loadIssue(
            at: IssuesSupport.route(15113)
        )

        #expect(loaded.iid == 15113)
        #expect(loaded.title == issue.title)
        #expect(
            adapters.reactions.rollup(
                for: .issue(
                    projectID: IssuesSupport.projectID,
                    number: 15113
                )
            )?.totalCount == 3
        )
    }

    @Test("A pull request is not an issue")
    func detailRejectsPullRequest() async throws {
        let json = try IssuesSupport.rawItem(
            GitHubIssuesFixtures.pullRequestNumber,
            in: GitHubIssuesFixtures.closedListJSON
        )
        let transport = GitHubRoutingTransport(routes: [
            "\(IssuesSupport.base)/issues/15127": .init(body: json)
        ])
        let adapters = IssuesSupport.makeAdapters(transport)

        await #expect(throws: ProviderError.api(.notFound)) {
            _ = try await adapters.issues.loadIssue(
                at: IssuesSupport.route(15127)
            )
        }
    }

    @Test(
        "REST failures reach the UI as session errors",
        arguments: [
            (404, ProviderError.api(.notFound)),
            (401, ProviderError.api(.unauthenticated)),
            (403, ProviderError.api(.forbidden)),
        ] as [(Int, ProviderError)]
    )
    func mapsFailures(status: Int, expected: ProviderError) async throws {
        let transport = GitHubRoutingTransport(routes: [
            "\(IssuesSupport.base)/issues/1": .init(
                body: Data(#"{"message":"x"}"#.utf8),
                statusCode: status
            )
        ])
        let adapters = IssuesSupport.makeAdapters(transport)

        await #expect(throws: expected) {
            _ = try await adapters.issues.loadIssue(
                at: IssuesSupport.route(1)
            )
        }
    }

    @Test("Rate limiting surfaces with its retry delay")
    func mapsRateLimit() async throws {
        let transport = GitHubRoutingTransport(routes: [
            "\(IssuesSupport.base)/issues/1": .init(
                body: Data(#"{"message":"limit"}"#.utf8),
                statusCode: 403,
                headers: [
                    "X-RateLimit-Remaining": "0",
                    "Retry-After": "60",
                ]
            )
        ])
        let adapters = IssuesSupport.makeAdapters(transport)

        await #expect(
            throws: ProviderError.api(
                .rateLimited(retryAfterSeconds: 60)
            )
        ) {
            _ = try await adapters.issues.loadIssue(
                at: IssuesSupport.route(1)
            )
        }
    }

    @Test("Cross-repository feeds stay unavailable until the Home phase")
    func assignedFeedIsUnavailable() async throws {
        let adapters = IssuesSupport.makeAdapters(
            GitHubRoutingTransport(routes: [:])
        )

        await #expect(throws: ProviderError.api(.notFound)) {
            _ = try await adapters.issues.loadIssuesPage(
                for: .assigned,
                after: nil
            )
        }
    }
}

// MARK: - Comments

@Suite("GitHub issue comments")
struct GitHubIssueCommentTests {
    @Test("Each comment becomes a single-note discussion")
    func mapsComments() async throws {
        let transport = GitHubRoutingTransport(routes: [
            "\(IssuesSupport.base)/issues/15019/comments?per_page=30":
                .init(
                    body: Data(
                        GitHubIssuesFixtures.comments15019JSON.utf8
                    )
                )
        ])
        let adapters = IssuesSupport.makeAdapters(transport)

        let page = try await adapters.discussions.loadDiscussionsPage(
            for: .issue(IssuesSupport.route(15019)),
            after: nil
        )

        #expect(page.items.count == 3)
        #expect(page.items.allSatisfy { $0.individualNote })
        #expect(page.items.allSatisfy { $0.notes.count == 1 })
        let first = try #require(page.items.first?.notes.first)
        #expect(first.kind == .individual)
        #expect(!first.isSystem)
        #expect(!first.isResolvable)
        #expect(first.author.username.isEmpty == false)
        #expect(first.body.isEmpty == false)
        #expect(page.items.map(\.id) == page.items.compactMap {
            $0.notes.first.map { String($0.id) }
        })

        // The one reacted-to comment feeds the display-only reactions.
        let reacted = try #require(
            page.items.compactMap(\.notes.first).first {
                adapters.reactions.rollup(for: .comment(id: $0.id))?
                    .totalCount == 1
            }
        )
        #expect(reacted.id == 6918756518)
    }

    @Test("Comments paginate through the Link header")
    func paginatesComments() async throws {
        let next =
            "https://api.github.com/repositories/\(IssuesSupport.projectID)/issues/15019/comments?per_page=30&page=2"
        let transport = GitHubRoutingTransport(routes: [
            "\(IssuesSupport.base)/issues/15019/comments?per_page=30":
                .init(
                    body: Data(
                        GitHubIssuesFixtures.comments15019JSON.utf8
                    ),
                    headers: ["Link": "<\(next)>; rel=\"next\""]
                ),
            "/repositories/\(IssuesSupport.projectID)/issues/15019/comments?per_page=30&page=2":
                .init(body: Data("[]".utf8)),
        ])
        let adapters = IssuesSupport.makeAdapters(transport)

        let first = try await adapters.discussions.loadDiscussionsPage(
            for: .issue(IssuesSupport.route(15019)),
            after: nil
        )
        let continuation = try #require(first.nextPageURL)
        let second = try await adapters.discussions.loadDiscussionsPage(
            for: .issue(IssuesSupport.route(15019)),
            after: continuation
        )

        #expect(second.items.isEmpty)
        #expect(second.nextPageURL == nil)
    }

    @Test("Pull request discussions are not served yet")
    func rejectsMergeRequestResource() async throws {
        let adapters = IssuesSupport.makeAdapters(
            GitHubRoutingTransport(routes: [:])
        )
        let route = GitLabMergeRequestRoute(
            projectID: 1,
            mergeRequestIID: 2
        )

        await #expect(throws: ProviderError.api(.notFound)) {
            _ = try await adapters.discussions.loadDiscussionsPage(
                for: .mergeRequest(route),
                after: nil
            )
        }
    }
}

// MARK: - Reactions

@Suite("GitHub reaction display")
struct GitHubReactionDisplayTests {
    @Test("Counters become emoji groups in picker order, never the viewer's own")
    func mapsRollupToGroups() async throws {
        let store = GitHubReactionRollupStore()
        store.record(
            GitHubReactionRollup(
                totalCount: 6,
                counts: ["+1": 3, "heart": 2, "hooray": 1]
            ),
            for: .issue(projectID: 1, number: 2)
        )
        let loader = GitHubReactionLoaderAdapter(store: store)

        let page = try await loader.loadReactionsPage(
            for: .resource(
                .issue(GitLabIssueRoute(projectID: 1, issueIID: 2))
            ),
            after: nil
        )
        let groups = GitLabEmojiReactionGroup.groups(
            awards: page.items,
            currentUserID: 42
        )

        #expect(groups.map(\.name) == ["thumbsup", "tada", "heart"])
        #expect(groups.map(\.count) == [3, 1, 2])
        #expect(groups.allSatisfy { !$0.isSelectedByCurrentUser })
        #expect(
            groups.map(\.display)
                == ["thumbsup", "tada", "heart"].map {
                    GitLabEmojiPickerItem.display(for: $0)
                }
        )
        #expect(groups.first?.display == "👍")
    }

    @Test("GitHub-only emoji render as emoji, not :name:")
    func displaysAdditionalEmoji() {
        #expect(GitLabEmojiPickerItem.display(for: "smile") == "😄")
        #expect(GitLabEmojiPickerItem.display(for: "confused") == "😕")
        #expect(GitLabEmojiPickerItem.display(for: "unheard") == ":unheard:")
    }

    @Test("A comment without counters shows no reactions")
    func emptyWithoutRollup() async throws {
        let loader = GitHubReactionLoaderAdapter(
            store: GitHubReactionRollupStore()
        )
        let page = try await loader.loadReactionsPage(
            for: .note(
                id: 5,
                in: .issue(GitLabIssueRoute(projectID: 1, issueIID: 2))
            ),
            after: nil
        )
        #expect(page.items.isEmpty)
    }

    @Test("Reaction writes stay unavailable until the write phase")
    func writesUnavailable() async throws {
        let loader = GitHubReactionLoaderAdapter(
            store: GitHubReactionRollupStore()
        )
        await #expect(throws: ProviderError.api(.notFound)) {
            _ = try await loader.addReaction(
                named: "thumbsup",
                to: .resource(
                    .issue(
                        GitLabIssueRoute(projectID: 1, issueIID: 2)
                    )
                )
            )
        }
    }
}

// MARK: - Open issue counter

@Suite("GitHub open issue counter")
struct GitHubOpenIssueCounterTests {
    @Test("Counts open issues through search, not open_issues_count")
    func countsThroughSearch() async throws {
        let transport = GitHubRoutingTransport(routes: [
            "/search/issues?q=repo:cli/cli%20type:issue%20state:open&per_page=1":
                .init(
                    body: Data(GitHubIssuesFixtures.searchJSON.utf8)
                )
        ])
        let adapters = IssuesSupport.makeAdapters(transport)

        let count = try await adapters.overview.loadOpenIssueCount(
            projectID: IssuesSupport.projectID
        )

        #expect(count == GitHubIssuesFixtures.openIssueSearchTotal)
        // The payload counter includes pull requests.
        #expect(
            GitHubIssuesFixtures.openIssueSearchTotal
                < GitHubIssuesFixtures.repositoryOpenIssuesCount
        )
    }

    @Test("A search failure is an error, not a zero")
    func searchFailure() async throws {
        let adapters = IssuesSupport.makeAdapters(
            GitHubRoutingTransport(routes: [:])
        )

        await #expect(throws: ProviderError.api(.notFound)) {
            _ = try await adapters.overview.loadOpenIssueCount(
                projectID: IssuesSupport.projectID
            )
        }
    }

    @Test("GitLab loaders keep the project's own counter")
    func defaultCountIsNil() async throws {
        struct Stub: GitLabProjectOverviewLoading {
            func loadLanguages(projectID: Int) async throws(ProviderError)
                -> [GitLabProjectLanguage] { [] }
            func loadOpenMergeRequestCount(projectID: Int)
                async throws(ProviderError) -> Int? { nil }
            func loadBranchCount(projectID: Int)
                async throws(ProviderError) -> Int? { nil }
            func loadReleaseCount(projectID: Int)
                async throws(ProviderError) -> Int? { nil }
            func loadLatestPipeline(projectID: Int)
                async throws(ProviderError) -> GitLabPipeline? { nil }
            func loadPipelinesPage(projectID: Int, after: URL?)
                async throws(ProviderError)
                -> ResourcePage<GitLabPipeline>
            {
                ResourcePage(items: [], nextPageURL: nil)
            }
        }

        let value: (any GitLabProjectOverviewLoading) = Stub()
        let count = try await value.loadOpenIssueCount(projectID: 1)
        #expect(count == nil)
    }
}

// MARK: - Images

@Suite("GitHub image requests")
struct GitHubImageRequestTests {
    @Test("The public-image policy never attaches a credential")
    func unauthenticatedPolicy() throws {
        let policy = GitLabMarkdownImageRequestPolicy()

        for address in [
            "https://github.com/user-attachments/assets/29698ef3",
            "https://avatars.githubusercontent.com/u/1?v=4",
            "https://api.github.com/user",
            "https://github-production-user-asset.s3.amazonaws.com/1/a.png",
        ] {
            let url = try #require(URL(string: address))
            let request = try #require(policy.request(for: url))
            #expect(
                request.value(forHTTPHeaderField: "Authorization") == nil
            )
            #expect(
                request.value(forHTTPHeaderField: "PRIVATE-TOKEN") == nil
            )
            let redirect = try #require(
                policy.redirectedRequest(to: url)
            )
            #expect(
                redirect.value(forHTTPHeaderField: "Authorization") == nil
            )
        }
    }

    @Test("The public-image policy still refuses non-HTTPS URLs")
    func unauthenticatedPolicyRequiresHTTPS() throws {
        let policy = GitLabMarkdownImageRequestPolicy()
        let url = try #require(
            URL(string: "http://avatars.githubusercontent.com/u/1")
        )
        #expect(policy.request(for: url) == nil)
    }
}

@Suite("GitHub reaction model")
@MainActor
struct GitHubReactionModelTests {
    @Test("The reactions model shows roll-up counters read-only")
    func modelShowsCounters() async {
        let store = GitHubReactionRollupStore()
        store.record(
            GitHubReactionRollup(totalCount: 3, counts: ["+1": 3]),
            for: .issue(projectID: 1, number: 2)
        )
        let loader = GitHubReactionLoaderAdapter(store: store)
        let model = GitLabEmojiReactionsModel(
            awardable: .resource(
                .issue(GitLabIssueRoute(projectID: 1, issueIID: 2))
            ),
            currentUserID: 42,
            apiAccess: .readOnly,
            loader: loader,
            mutator: loader
        )

        await model.loadIfNeeded()

        #expect(model.loadError == nil)
        #expect(model.groups.map(\.count) == [3])
        #expect(!model.hasWriteAccess)
    }
}
