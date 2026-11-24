import Foundation
import Testing

@testable import GitMobile

// MARK: - Support

private enum PullSupport {
    typealias Fixtures = GitHubPullRequestFixtures
    typealias Transport = GitHubRoutingTransport

    static let projectID = Fixtures.repositoryID
    static let fullPath = Fixtures.repositoryPath
    static let base = "/repos/cli/cli"

    static func makeAdapters(
        _ transport: GitHubRoutingTransport
    ) -> (
        loader: GitHubMergeRequestLoaderAdapter<Transport>,
        discussions: GitHubDiscussionLoaderAdapter<Transport>,
        pipelines: GitHubPipelineLoaderAdapter<Transport>,
        overview: GitHubProjectOverviewAdapter<Transport>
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
        return (
            GitHubMergeRequestLoaderAdapter(
                client: client,
                resolver: resolver
            ),
            GitHubDiscussionLoaderAdapter(
                client: client,
                resolver: resolver,
                reactions: GitHubReactionRollupStore()
            ),
            GitHubPipelineLoaderAdapter(
                client: client,
                resolver: resolver
            ),
            GitHubProjectOverviewAdapter(
                client: client,
                resolver: resolver
            )
        )
    }

    static func decode<Value: Decodable>(
        _ type: Value.Type,
        _ json: String
    ) throws -> Value {
        try JSONDecoder.withGitHubDates().decode(
            type,
            from: Data(json.utf8)
        )
    }

    static func pull(
        _ number: Int,
        in json: String
    ) throws -> GitHubPullRequest {
        let pulls = try decode([GitHubPullRequest].self, json)
        return try #require(pulls.first { $0.number == number })
    }

    static func route(_ number: Int) -> GitLabMergeRequestRoute {
        GitLabMergeRequestRoute(
            projectID: projectID,
            mergeRequestIID: number
        )
    }

    static func listKey(state: String, perPage: Int) -> String {
        "\(base)/pulls?state=\(state)&sort=updated"
            + "&direction=desc&per_page=\(perPage)"
    }

    static func reply(
        _ json: String,
        headers: [String: String] = [:]
    ) -> GitHubRoutingTransport.Reply {
        .init(body: Data(json.utf8), headers: headers)
    }

    /// Everything the detail of PR 15100 asks for.
    static func reviewedRoutes()
        -> [String: GitHubRoutingTransport.Reply]
    {
        let sha = Fixtures.reviewedHeadSHA
        return [
            "\(base)/pulls/15100": reply(Fixtures.detail15100JSON),
            "\(base)/pulls/15100/reviews?per_page=100":
                reply(Fixtures.reviews15100JSON),
            "\(base)/pulls/15100/comments?per_page=100":
                reply(Fixtures.reviewComments15100JSON),
            "\(base)/issues/15100/comments?per_page=100": reply("[]"),
            "\(base)/commits/\(sha)/check-runs?per_page=100":
                reply(Fixtures.checkRuns15100JSON),
            "\(base)/commits/\(sha)/status":
                reply(
                    #"{"state":"pending","total_count":0,"statuses":[]}"#
                ),
        ]
    }

    static func mapped(
        _ number: Int,
        in json: String
    ) throws -> GitLabMergeRequest {
        GitLabMergeRequest(
            try pull(number, in: json),
            projectID: projectID,
            repositoryPath: fullPath
        )
    }
}

// MARK: - Wire models

@Suite("GitHub pull request wire models")
struct GitHubPullRequestWireModelTests {
    @Test("Decodes a real open pull request list item")
    func decodesListItem() throws {
        let pull = try PullSupport.pull(
            15100,
            in: GitHubPullRequestFixtures.openListJSON
        )

        #expect(pull.state == "open")
        #expect(!pull.isDraft)
        #expect(!pull.isMerged)
        #expect(pull.head.ref == "bagtoad/oauth-logout-revocation")
        #expect(pull.base.ref == "trunk")
        #expect(pull.head.repositoryFullName == "cli/cli")
        #expect(pull.requestedReviewers.map(\.login) == ["babakks"])
        // The list payload carries none of the detail counters.
        #expect(pull.mergeableState == nil)
        #expect(pull.comments == nil)
        #expect(pull.changedFiles == nil)
    }

    @Test("Decodes the detail counters and mergeable_state")
    func decodesDetail() throws {
        let pull = try PullSupport.decode(
            GitHubPullRequest.self,
            GitHubPullRequestFixtures.detail15100JSON
        )

        #expect(pull.mergeableState == "blocked")
        #expect(pull.mergeable == true)
        #expect(pull.merged == false)
        #expect(pull.comments == 0)
        #expect(pull.reviewComments == 14)
        #expect(pull.commits == 6)
        #expect(pull.changedFiles == 10)
        #expect(pull.additions == 1408)
        #expect(pull.deletions == 70)
    }

    @Test("A merged pull request is closed with merged_at and merged_by")
    func decodesMerged() throws {
        let pull = try PullSupport.decode(
            GitHubPullRequest.self,
            GitHubPullRequestFixtures.detail15095JSON
        )

        #expect(pull.state == "closed")
        #expect(pull.isMerged)
        #expect(pull.mergedAt != nil)
        #expect(pull.mergedBy?.login == "babakks")
    }

    @Test("Decodes reviews, inline comments and a file without patch")
    func decodesReviewPayloads() throws {
        let reviews = try PullSupport.decode(
            [GitHubPullReview].self,
            GitHubPullRequestFixtures.reviews15100JSON
        )
        #expect(reviews.map(\.state).contains("CHANGES_REQUESTED"))

        let comments = try PullSupport.decode(
            [GitHubPullReviewComment].self,
            GitHubPullRequestFixtures.reviewComments15100JSON
        )
        #expect(comments.count == 14)
        let current = try #require(
            comments.first { $0.id == 4_633_186_860 }
        )
        #expect(current.line == 30)
        #expect(current.side == "RIGHT")
        #expect(comments.first { $0.id == 4_622_141_622 }?.line == nil)

        let files = try PullSupport.decode(
            [GitHubPullFile].self,
            GitHubPullRequestFixtures.filesBinaryJSON
        )
        #expect(files.first?.patch == nil)
        #expect(files.first?.changes == 0)
    }

    @Test("Tolerates null fields, a deleted fork and unknown values")
    func toleratesOlderShapes() throws {
        let json = """
        {"id": 1, "number": 7, "title": "T", "state": "weird",
         "draft": null, "user": null, "labels": null,
         "assignees": null, "requested_reviewers": null,
         "created_at": "2026-11-01T10:00:00Z",
         "updated_at": "2026-11-01T10:00:00Z",
         "mergeable_state": "future_state",
         "head": {"ref": "f", "sha": "a", "repo": null},
         "base": {"ref": "main", "sha": "b",
                  "repo": {"id": 1, "full_name": "o/r"}},
         "future_field": [1]}
        """
        let pull = try PullSupport.decode(
            GitHubPullRequest.self,
            json
        )
        #expect(pull.head.repositoryID == nil)
        #expect(!pull.isDraft)
        #expect(pull.labels.isEmpty)

        let mapped = GitLabMergeRequest(
            pull,
            projectID: 1,
            repositoryPath: "o/r"
        )
        #expect(mapped.author.username == "ghost")
        #expect(mapped.stateKind == .unknown)
        #expect(mapped.gitHub?.mergeableState == .unknown)
    }

    @Test("Check runs and statuses decode with unknown conclusions")
    func decodesChecks() throws {
        let runs = try PullSupport.decode(
            GitHubCheckRunsResponse.self,
            GitHubPullRequestFixtures.checkRuns14927JSON
        )
        #expect(runs.totalCount == 26)
        #expect(
            runs.checkRuns.filter { $0.conclusion == "failure" }.count
                == 1
        )
        let status = try PullSupport.decode(
            GitHubCombinedStatus.self,
            GitHubPullRequestFixtures.status14927JSON
        )
        #expect(status.totalCount == 0)
    }
}

// MARK: - Mapping

@Suite("GitHub pull request mapping")
struct GitHubPullRequestMappingTests {
    @Test("Open, draft, closed and merged map onto the GitLab states")
    func mapsStates() throws {
        let open = try PullSupport.mapped(
            15100,
            in: GitHubPullRequestFixtures.openListJSON
        )
        #expect(open.stateKind == .opened)
        #expect(open.state == "opened")
        #expect(!open.isDraft)

        let draft = try PullSupport.mapped(
            14927,
            in: GitHubPullRequestFixtures.openListJSON
        )
        #expect(draft.stateKind == .opened)
        #expect(draft.isDraft)

        let closed = try PullSupport.mapped(
            15127,
            in: GitHubPullRequestFixtures.closedListJSON
        )
        #expect(closed.stateKind == .closed)
        #expect(closed.mergedAt == nil)
        #expect(closed.closedAt != nil)

        let merged = try PullSupport.mapped(
            15095,
            in: GitHubPullRequestFixtures.closedListJSON
        )
        #expect(merged.stateKind == .merged)
        #expect(merged.mergedAt != nil)
    }

    @Test("Identifiers, references, branches and diff version")
    func mapsIdentity() throws {
        let pull = try PullSupport.pull(
            15100,
            in: GitHubPullRequestFixtures.openListJSON
        )
        let mapped = GitLabMergeRequest(
            pull,
            projectID: PullSupport.projectID,
            repositoryPath: "cli/cli"
        )

        #expect(mapped.iid == 15100)
        #expect(mapped.id == pull.id)
        #expect(mapped.projectID == PullSupport.projectID)
        #expect(mapped.references.full == "cli/cli#15100")
        #expect(mapped.references.short == "#15100")
        #expect(mapped.sourceBranch == "bagtoad/oauth-logout-revocation")
        #expect(mapped.targetBranch == "trunk")
        #expect(mapped.sha == pull.head.sha)
        #expect(mapped.diffHeadSHA == pull.head.sha)
        #expect(mapped.diffRefs?.baseSHA == pull.base.sha)
        #expect(mapped.diffRefs?.startSHA == pull.base.sha)
        #expect(mapped.diffRefs?.identity != nil)
        #expect(mapped.reviewers.map(\.username) == ["babakks"])
        #expect(mapped.webURL == pull.htmlURL)
    }

    @Test("A fork head shows its owner:branch label")
    func mapsForkLabel() throws {
        let pull = try PullSupport.pull(
            15111,
            in: GitHubPullRequestFixtures.openListJSON
        )
        let mapped = GitLabMergeRequest(
            pull,
            projectID: PullSupport.projectID,
            repositoryPath: "cli/cli"
        )
        #expect(mapped.sourceBranch.hasPrefix("lazerg:"))
        #expect(mapped.gitHub?.forkHeadLabel != nil)
    }

    @Test("List payloads show no comment counter, detail payloads do")
    func notesCountOnlyWhenKnown() throws {
        let listed = try PullSupport.mapped(
            15100,
            in: GitHubPullRequestFixtures.openListJSON
        )
        #expect(!listed.showsNotesCount)

        let detail = GitLabMergeRequest(
            try PullSupport.decode(
                GitHubPullRequest.self,
                GitHubPullRequestFixtures.detail15100JSON
            ),
            projectID: PullSupport.projectID,
            repositoryPath: "cli/cli"
        )
        #expect(detail.showsNotesCount)
        #expect(detail.userNotesCount == 14)
        #expect(detail.changesCount == "10")
    }

    @Test("Finished pull requests do not wait for reviewers")
    func closedHasNoReviewers() throws {
        let pull = try PullSupport.decode(
            GitHubPullRequest.self,
            GitHubPullRequestFixtures.detail15095JSON
        )
        let mapped = GitLabMergeRequest(
            pull,
            projectID: 1,
            repositoryPath: "cli/cli"
        )
        #expect(mapped.reviewers.isEmpty)
    }

    @Test("Every mergeable_state value maps, unknown ones included")
    func mapsMergeableStates() {
        typealias State = GitHubPullRequestInfo.MergeableState
        #expect(State(rawValue: "clean") == .clean)
        #expect(State(rawValue: "dirty") == .dirty)
        #expect(State(rawValue: "unstable") == .unstable)
        #expect(State(rawValue: "blocked") == .blocked)
        #expect(State(rawValue: "behind") == .behind)
        #expect(State(rawValue: "draft") == .draft)
        #expect(State(rawValue: "has_hooks") == .hasHooks)
        #expect(State(rawValue: "unknown") == .unknown)
        #expect(State(rawValue: nil) == .unknown)
        #expect(State(rawValue: "from_the_future") == .unknown)
    }

    @Test("Check summary: failing beats running beats passing")
    func summarisesChecks() throws {
        let runs = try PullSupport.decode(
            GitHubCheckRunsResponse.self,
            GitHubPullRequestFixtures.checkRuns14927JSON
        )
        let checks = GitHubPullRequestInfo.Checks(
            checkRuns: runs.checkRuns,
            status: nil
        )
        #expect(checks.failed == 1)
        #expect(checks.passed == 12)
        #expect(checks.skipped == 13)
        #expect(checks.verdict == .failing)

        let running = GitHubPullRequestInfo.Checks(
            checkRuns: [
                GitHubCheckRun(
                    id: 1,
                    name: "a",
                    status: "in_progress"
                ),
                GitHubCheckRun(
                    id: 2,
                    name: "b",
                    status: "completed",
                    conclusion: "success"
                ),
            ],
            status: GitHubCombinedStatus(
                state: "success",
                totalCount: 1,
                statuses: [.init(state: "success", context: "ci")]
            )
        )
        #expect(running.verdict == .pending)
        #expect(running.passed == 2)

        #expect(
            GitHubPullRequestInfo.Checks(checkRuns: [], status: nil)
                .verdict == .none
        )
        // A new conclusion is never reported as a pass.
        #expect(
            GitHubPullRequestInfo.Checks(
                checkRuns: [
                    GitHubCheckRun(
                        id: 3,
                        name: "c",
                        status: "completed",
                        conclusion: "startup_failure"
                    )
                ],
                status: nil
            ).verdict == .failing
        )
    }

    @Test("Review summary: the latest verdict of each reviewer wins")
    func summarisesReviews() throws {
        let reviews = try PullSupport.decode(
            [GitHubPullReview].self,
            GitHubPullRequestFixtures.reviews15100JSON
        )
        let summary = GitHubPullRequestInfo.Reviews(
            reviews: reviews,
            requestedReviewers: []
        )
        #expect(
            summary.changesRequestedBy.map(\.username) == ["babakks"]
        )
        // Plain comments never count as a verdict.
        #expect(summary.approvedBy.isEmpty)

        let user = GitHubIssueUser(id: 1, login: "a")
        let date = Date(timeIntervalSince1970: 100)
        let flipped = GitHubPullRequestInfo.Reviews(
            reviews: [
                GitHubPullReview(
                    id: 2,
                    user: user,
                    state: "APPROVED",
                    submittedAt: date.addingTimeInterval(10)
                ),
                GitHubPullReview(
                    id: 1,
                    user: user,
                    state: "CHANGES_REQUESTED",
                    submittedAt: date
                ),
                GitHubPullReview(
                    id: 3,
                    user: user,
                    state: "COMMENTED",
                    submittedAt: date.addingTimeInterval(20)
                ),
            ],
            requestedReviewers: []
        )
        #expect(flipped.approvedBy.map(\.username) == ["a"])
        #expect(flipped.changesRequestedBy.isEmpty)
    }

    @Test("File mapping: renamed, added, and files without patch")
    func mapsFiles() throws {
        let renamed = GitLabDiffFile(
            GitHubPullFile(
                filename: "b.swift",
                status: "renamed",
                additions: 1,
                deletions: 1,
                changes: 2,
                patch: "@@ -1 +1 @@\n-a\n+b",
                previousFilename: "a.swift"
            )
        )
        #expect(renamed.kind == .renamed)
        #expect(renamed.oldPath == "a.swift")
        #expect(renamed.availability == .available)

        let added = GitLabDiffFile(
            GitHubPullFile(
                filename: "n.swift",
                status: "added",
                patch: "@@ -0,0 +1 @@\n+x"
            )
        )
        #expect(added.kind == .added)

        // Binary: no patch, no changed lines.
        let binary = GitLabDiffFile(
            try #require(
                try PullSupport.decode(
                    [GitHubPullFile].self,
                    GitHubPullRequestFixtures.filesBinaryJSON
                ).first
            )
        )
        #expect(binary.availability == .missingText)

        // Changed lines but no patch: too large for GitHub to render.
        let large = GitLabDiffFile(
            GitHubPullFile(
                filename: "big.json",
                status: "modified",
                additions: 9000,
                deletions: 10,
                changes: 9010
            )
        )
        #expect(large.availability == .tooLarge)
    }
}

// MARK: - Loader

@Suite("GitHub merge request loader")
struct GitHubMergeRequestLoaderTests {
    @Test("Open list: first page, query and no writes")
    func loadsOpenList() async throws {
        let transport = GitHubRoutingTransport(routes: [
            PullSupport.listKey(state: "open", perPage: 30):
                PullSupport.reply(
                    GitHubPullRequestFixtures.openListJSON
                )
        ])
        let adapters = PullSupport.makeAdapters(transport)

        let page = try await adapters.loader
            .loadProjectMergeRequestsPage(
                projectID: PullSupport.projectID,
                state: .opened,
                after: nil
            )

        #expect(
            page.items.map(\.iid) == [15100, 15117, 15111, 15108, 14927]
        )
        #expect(page.items.allSatisfy { $0.gitHub != nil })
        #expect(
            transport.requests.allSatisfy { $0.httpMethod == "GET" }
        )
    }

    @Test("Closed list splits merged from closed by merged_at")
    func splitsMergedAndClosed() async throws {
        let transport = GitHubRoutingTransport(routes: [
            PullSupport.listKey(state: "closed", perPage: 50):
                PullSupport.reply(
                    GitHubPullRequestFixtures.closedListJSON
                )
        ])
        let adapters = PullSupport.makeAdapters(transport)

        let merged = try await adapters.loader
            .loadProjectMergeRequestsPage(
                projectID: PullSupport.projectID,
                state: .merged,
                after: nil
            )
        let closed = try await adapters.loader
            .loadProjectMergeRequestsPage(
                projectID: PullSupport.projectID,
                state: .closed,
                after: nil
            )

        #expect(merged.items.map(\.iid) == [15095, 15109])
        #expect(merged.items.allSatisfy { $0.stateKind == .merged })
        #expect(closed.items.map(\.iid) == [15127, 15128])
        #expect(closed.items.allSatisfy { $0.stateKind == .closed })
    }

    @Test("Follows Link and skips a page the filter empties")
    func skipsEmptyFilteredPage() async throws {
        let next =
            "https://api.github.com/repositories/\(PullSupport.projectID)/pulls?state=closed&page=2"
        let transport = GitHubRoutingTransport(routes: [
            PullSupport.listKey(state: "closed", perPage: 50):
                PullSupport.reply(
                    // Unmerged only: nothing for the merged tab.
                    GitHubPullRequestFixtures.closedListJSON
                        .replacingOccurrences(
                            of: #""merged_at":"2026"#,
                            with: #""merged_at_x":"2026"#
                        ),
                    headers: ["Link": "<\(next)>; rel=\"next\""]
                ),
            "/repositories/\(PullSupport.projectID)/pulls?state=closed&page=2":
                PullSupport.reply(
                    GitHubPullRequestFixtures.closedListJSON
                ),
        ])
        let adapters = PullSupport.makeAdapters(transport)

        let page = try await adapters.loader
            .loadProjectMergeRequestsPage(
                projectID: PullSupport.projectID,
                state: .merged,
                after: nil
            )

        #expect(page.items.map(\.iid) == [15095, 15109])
        #expect(transport.requests.count == 2)
    }

    @Test("Foreign pagination links are rejected")
    func rejectsForeignNextURL() async throws {
        let adapters = PullSupport.makeAdapters(
            GitHubRoutingTransport(routes: [:])
        )
        await #expect(throws: ProviderError.self) {
            _ = try await adapters.loader.loadProjectMergeRequestsPage(
                projectID: PullSupport.projectID,
                state: .opened,
                after: URL(string: "https://evil.example/pulls?page=2")
            )
        }
    }

    @Test("Assigned list: search by assignee, mapped, Link paging")
    func loadsAssignedSearch() async throws {
        let query =
            "/search/issues?q=assignee:@me%20is:open%20type:pr"
            + "&sort=updated&order=desc&per_page=30"
        let next =
            "https://api.github.com\(query)&page=2"
        let transport = GitHubRoutingTransport(routes: [
            query: PullSupport.reply(
                GitHubSearchFixtures.pullRequestsJSON,
                headers: ["Link": "<\(next)>; rel=\"next\""]
            ),
            query + "&page=2": PullSupport.reply(
                #"{"total_count":0,"items":[]}"#
            ),
        ])
        let adapters = PullSupport.makeAdapters(transport)

        let first = try await adapters.loader
            .loadMergeRequestsPage(for: .assigned, after: nil)

        let mergeRequest = try #require(first.mergeRequests.first)
        #expect(mergeRequest.iid == 15128)
        #expect(mergeRequest.references.full == "cli/cli#15128")
        #expect(
            mergeRequest.projectID
                == gitHubSearchRepositoryID(path: "cli/cli")
        )
        #expect(first.nextPageURL != nil)

        let second = try await adapters.loader
            .loadMergeRequestsPage(
                for: .assigned,
                after: first.nextPageURL
            )
        #expect(second.mergeRequests.isEmpty)
        #expect(second.nextPageURL == nil)
        #expect(transport.requests.count == 2)
    }

    @Test("Created and review-requested lists use their own qualifiers")
    func modesUseOwnQualifiers() async throws {
        let empty = PullSupport.reply(#"{"total_count":0,"items":[]}"#)
        let suffix = "&sort=updated&order=desc&per_page=30"
        let transport = GitHubRoutingTransport(routes: [
            "/search/issues?q=author:@me%20is:open%20type:pr\(suffix)":
                empty,
            "/search/issues?q=review-requested:@me%20is:open%20type:pr\(suffix)":
                empty,
        ])
        let adapters = PullSupport.makeAdapters(transport)

        _ = try await adapters.loader
            .loadMergeRequestsPage(for: .created, after: nil)
        _ = try await adapters.loader
            .loadMergeRequestsPage(for: .reviewRequested, after: nil)

        #expect(transport.requests.count == 2)
    }

    @Test("Detail joins reviews and checks and feeds the diff summary")
    func loadsDetail() async throws {
        let transport = GitHubRoutingTransport(
            routes: PullSupport.reviewedRoutes()
        )
        let adapters = PullSupport.makeAdapters(transport)

        let merge = try await adapters.loader.loadMergeRequest(
            at: PullSupport.route(15100)
        )

        let info = try #require(merge.gitHub)
        #expect(info.mergeableState == .blocked)
        #expect(info.checks?.passed == 11)
        #expect(info.checks?.verdict == .passing)
        #expect(
            info.reviews?.changesRequestedBy.map(\.username)
                == ["babakks"]
        )
        #expect(info.reviews?.requested.map(\.username) == ["babakks"])
        #expect(info.commentCount == 14)
        #expect(
            transport.requests.allSatisfy { $0.httpMethod == "GET" }
        )

        let summary = try await adapters.loader
            .loadMergeRequestDiffSummary(mergeRequestID: merge.id)
        #expect(
            summary
                == .available(
                    GitLabMergeRequestDiffSummary(
                        additions: 1408,
                        deletions: 70,
                        changes: 1478,
                        fileCount: 10
                    )
                )
        )
        let unknown = try await adapters.loader
            .loadMergeRequestDiffSummary(mergeRequestID: 1)
        #expect(unknown == .unavailable)
    }

    @Test("Failing reviews or checks do not fail the detail")
    func detailToleratesAuxiliaryFailures() async throws {
        let transport = GitHubRoutingTransport(routes: [
            "\(PullSupport.base)/pulls/15100": PullSupport.reply(
                GitHubPullRequestFixtures.detail15100JSON
            )
        ])
        let adapters = PullSupport.makeAdapters(transport)

        let merge = try await adapters.loader.loadMergeRequest(
            at: PullSupport.route(15100)
        )

        #expect(merge.iid == 15100)
        #expect(merge.gitHub?.checks == nil)
        #expect(merge.gitHub?.reviews == nil)
    }

    @Test("A missing pull request surfaces not found")
    func detailNotFound() async throws {
        let adapters = PullSupport.makeAdapters(
            GitHubRoutingTransport(routes: [:])
        )
        await #expect(throws: ProviderError.api(.notFound)) {
            _ = try await adapters.loader.loadMergeRequest(
                at: PullSupport.route(1)
            )
        }
    }

    @Test("GitHub has no approvals: the approval seam says unavailable")
    func approvalsUnavailable() async throws {
        let adapters = PullSupport.makeAdapters(
            GitHubRoutingTransport(routes: [:])
        )
        let availability = try await adapters.loader
            .loadMergeRequestApproval(at: PullSupport.route(15100))
        #expect(availability == .unavailable)
    }

    @Test("Changed files paginate and keep files without patch")
    func loadsFiles() async throws {
        let next =
            "https://api.github.com/repositories/\(PullSupport.projectID)/pulls/15100/files?page=2"
        let transport = GitHubRoutingTransport(routes: [
            "\(PullSupport.base)/pulls/15100/files?per_page=100":
                PullSupport.reply(
                    GitHubPullRequestFixtures.files15100JSON,
                    headers: ["Link": "<\(next)>; rel=\"next\""]
                ),
            "/repositories/\(PullSupport.projectID)/pulls/15100/files?page=2":
                PullSupport.reply(
                    GitHubPullRequestFixtures.filesBinaryJSON
                ),
        ])
        let adapters = PullSupport.makeAdapters(transport)

        let first = try await adapters.loader
            .loadMergeRequestDiffsPage(
                at: PullSupport.route(15100),
                headSHA: GitHubPullRequestFixtures.reviewedHeadSHA,
                after: nil
            )
        #expect(first.files.count == 4)
        #expect(
            first.files.first?.newPath == "internal/authflow/revoke.go"
        )
        #expect(first.files.first?.kind == .added)
        #expect(first.files.allSatisfy { $0.availability == .available })

        let second = try await adapters.loader
            .loadMergeRequestDiffsPage(
                at: PullSupport.route(15100),
                headSHA: GitHubPullRequestFixtures.reviewedHeadSHA,
                after: try #require(first.nextPageURL)
            )
        #expect(second.files.first?.availability == .missingText)
        #expect(second.nextPageURL == nil)
    }

    @Test("Open pull request count comes from search")
    func countsThroughSearch() async throws {
        let transport = GitHubRoutingTransport(routes: [
            "/search/issues?q=repo:cli/cli%20type:pr%20state:open&per_page=1":
                PullSupport.reply(
                    #"{"total_count":59,"items":[]}"#
                )
        ])
        let adapters = PullSupport.makeAdapters(transport)

        let count = try await adapters.overview.loadOpenMergeRequestCount(
            projectID: PullSupport.projectID
        )
        #expect(count == 59)
    }

    @Test("Pull request pipelines are the runs on the head commit")
    func loadsPipelinesByHeadSHA() async throws {
        let sha = GitHubPullRequestFixtures.draftHeadSHA
        let transport = GitHubRoutingTransport(routes: [
            "\(PullSupport.base)/pulls/14927": PullSupport.reply(
                GitHubPullRequestFixtures.detail14927JSON
            ),
            "\(PullSupport.base)/actions/runs?per_page=30&head_sha=\(sha)":
                PullSupport.reply(
                    GitHubPullRequestFixtures.runs14927JSON
                ),
        ])
        let adapters = PullSupport.makeAdapters(transport)

        let page = try await adapters.pipelines
            .loadMergeRequestPipelinesPage(
                at: PullSupport.route(14927),
                after: nil
            )

        #expect(page.items.count == 6)
        #expect(
            transport.requests.allSatisfy { $0.httpMethod == "GET" }
        )
    }
}

// MARK: - Discussions

@Suite("GitHub pull request discussions")
struct GitHubPullRequestDiscussionTests {
    private func discussions(
        for number: Int,
        routes: [String: GitHubRoutingTransport.Reply]
    ) async throws -> [GitLabDiscussion] {
        let adapters = PullSupport.makeAdapters(
            GitHubRoutingTransport(routes: routes)
        )
        return try await adapters.discussions.loadDiscussionsPage(
            for: .mergeRequest(PullSupport.route(number)),
            after: nil
        ).items
    }

    @Test("Reviews with a verdict or body and inline threads, in time order")
    func buildsConversation() async throws {
        let list = try await discussions(
            for: 15100,
            routes: PullSupport.reviewedRoutes()
        )

        let threads = list.filter { !$0.individualNote }
        let individual = list.filter(\.individualNote)

        // 14 inline comments in 6 threads: 6 roots, replies grouped.
        #expect(threads.count == 6)
        #expect(
            threads.map(\.notes.count).reduce(0, +) == 14
        )
        let longThread = try #require(
            threads.first { $0.id == "thread-4633186860" }
        )
        #expect(longThread.notes.count == 4)
        #expect(longThread.notes.allSatisfy { $0.kind == .diff })

        // Copilot's body review and the CHANGES_REQUESTED verdict;
        // the empty COMMENTED reviews only wrap inline comments.
        #expect(individual.count == 2)
        let verdict = try #require(
            individual.first { $0.id == "review-5980848725" }
        )
        #expect(
            verdict.notes[0].body.hasPrefix("**Requested changes**")
        )

        let times = list.compactMap { $0.notes.first?.createdAt }
        #expect(times == times.sorted())
        #expect(
            list.flatMap(\.notes).allSatisfy {
                !$0.isResolvable && !$0.isSystem
            }
        )
    }

    @Test("A current thread sits on the head diff, an outdated one does not")
    func positionsFollowTheDiffVersion() async throws {
        let list = try await discussions(
            for: 15100,
            routes: PullSupport.reviewedRoutes()
        )
        let pull = try PullSupport.decode(
            GitHubPullRequest.self,
            GitHubPullRequestFixtures.detail15100JSON
        )
        let current = try #require(
            GitLabDiffVersionHelper.version(pull)
        )

        let index = GitLabDiffDiscussionIndex(
            discussions: list.filter { !$0.individualNote },
            currentVersion: current
        )

        // 4633186860 (revoke.go:30, still on the head) is current;
        // the five other threads were written on older commits.
        #expect(index.currentDiscussionCount == 1)
        #expect(index.outdatedDiscussions.count == 5)
        let position = try #require(
            index.currentDiscussions.first?.notes.first?.position
        )
        #expect(position.displayPath == "internal/authflow/revoke.go")
        #expect(position.displayLine == 30)
    }

    @Test("PR conversation: issue comments, a review and a context-line thread")
    func contextLineThread() async throws {
        let routes: [String: GitHubRoutingTransport.Reply] = [
            "\(PullSupport.base)/pulls/15111": PullSupport.reply(
                GitHubPullRequestFixtures.detail15111JSON
            ),
            "\(PullSupport.base)/pulls/15111/reviews?per_page=100":
                PullSupport.reply(
                    GitHubPullRequestFixtures.reviews15111JSON
                ),
            "\(PullSupport.base)/pulls/15111/comments?per_page=100":
                PullSupport.reply(
                    GitHubPullRequestFixtures.reviewComments15111JSON
                ),
            "\(PullSupport.base)/issues/15111/comments?per_page=100":
                PullSupport.reply(
                    GitHubPullRequestFixtures.issueComments15111JSON
                ),
        ]
        let list = try await discussions(for: 15111, routes: routes)

        // Issue comment, Copilot review body, inline thread.
        #expect(list.count == 3)
        #expect(list.filter(\.individualNote).count == 2)
        let thread = try #require(list.first { !$0.individualNote })
        #expect(thread.notes.count == 2)

        let pull = try PullSupport.decode(
            GitHubPullRequest.self,
            GitHubPullRequestFixtures.detail15111JSON
        )
        let index = GitLabDiffDiscussionIndex(
            discussions: [thread],
            currentVersion: try #require(
                GitLabDiffVersionHelper.version(pull)
            )
        )
        #expect(index.currentDiscussionCount == 1)

        // The mapped position resolves to a real diff line position
        // (old and new line for a context line, or a single side).
        let position = try #require(thread.notes[0].position)
        let linePosition = try #require(position.linePosition)
        #expect(linePosition.displayLine == 579)
    }

    @Test("Pull request discussions use no write requests and one page")
    func readOnlyAndSinglePage() async throws {
        let transport = GitHubRoutingTransport(
            routes: PullSupport.reviewedRoutes()
        )
        let adapters = PullSupport.makeAdapters(transport)

        let page = try await adapters.discussions.loadDiscussionsPage(
            for: .mergeRequest(PullSupport.route(15100)),
            after: nil
        )
        #expect(page.nextPageURL == nil)
        #expect(
            transport.requests.allSatisfy { $0.httpMethod == "GET" }
        )

        let continuation = try await adapters.discussions
            .loadDiscussionsPage(
                for: .mergeRequest(PullSupport.route(15100)),
                after: URL(string: "https://api.github.com/x")
            )
        #expect(continuation.items.isEmpty)
    }

    @Test("A failing source fails the whole conversation")
    func failureIsNotSilentlyPartial() async throws {
        var routes = PullSupport.reviewedRoutes()
        routes.removeValue(
            forKey:
                "\(PullSupport.base)/pulls/15100/comments?per_page=100"
        )
        await #expect(throws: ProviderError.api(.notFound)) {
            _ = try await discussions(for: 15100, routes: routes)
        }
    }
}

private enum GitLabDiffVersionHelper {
    static func version(
        _ pull: GitHubPullRequest
    ) -> GitLabMergeRequestDiffVersionIdentity? {
        GitLabMergeRequestDiffVersionIdentity(
            baseSHA: pull.base.sha,
            startSHA: pull.base.sha,
            headSHA: pull.head.sha
        )
    }
}

@Suite("GitHub diff hunk geometry")
struct GitHubDiffHunkTests {
    @Test("Context line: old line differs from the new line by the offset")
    func contextLine() throws {
        let tail = try #require(
            GitHubDiffHunk.tail(
                "@@ -10,3 +12,4 @@ func a()\n a\n+b\n c"
            )
        )
        #expect(tail.kind == .context)
        // Last context line is old 11 / new 14: offset -3.
        #expect(tail.offset == -3)
    }

    @Test("Added and removed last lines are told apart")
    func additionAndDeletion() {
        #expect(
            GitHubDiffHunk.tail("@@ -1,2 +1,2 @@\n a\n+b")?.kind
                == .addition
        )
        #expect(
            GitHubDiffHunk.tail("@@ -1,2 +1,2 @@\n a\n-b")?.kind
                == .deletion
        )
    }

    @Test("No-newline markers and malformed hunks are tolerated")
    func tolerance() {
        #expect(
            GitHubDiffHunk.tail(
                "@@ -1 +1 @@\n-a\n\\ No newline at end of file"
            )?.kind == .deletion
        )
        #expect(GitHubDiffHunk.tail("not a hunk") == nil)
        #expect(GitHubDiffHunk.tail(nil) == nil)
    }

    @Test("Position of a LEFT-side comment is an old line")
    func leftSide() {
        let comment = GitHubPullReviewComment(
            id: 1,
            diffHunk: "@@ -5,2 +5,1 @@\n-x",
            path: "a.swift",
            createdAt: Date(),
            updatedAt: Date(),
            line: 5,
            side: "LEFT"
        )
        let pull = GitHubPullRequest(
            id: 1,
            number: 1,
            title: "t",
            state: "open",
            createdAt: Date(),
            updatedAt: Date(),
            head: GitHubPullBranch(ref: "h", sha: "head"),
            base: GitHubPullBranch(ref: "b", sha: "base")
        )
        let position = GitHubPullDiscussions.position(
            of: comment,
            pull: pull
        )
        #expect(position.oldLine == 5)
        #expect(position.newLine == nil)
        #expect(position.headSHA == "head")
    }
}

// MARK: - Status presentation and manifest

@Suite("GitHub pull request status and horizons")
struct GitHubPullRequestStatusTests {
    private func presentation(
        state: GitHubPullRequestInfo.MergeableState,
        draft: Bool = false,
        checks: GitHubPullRequestInfo.Checks? = nil,
        reviews: GitHubPullRequestInfo.Reviews? = nil,
        pullState: String = "open",
        merged: Bool = false
    ) throws -> GitHubPullRequestStatusPresentation {
        var mergeRequest = GitLabMergeRequest(
            GitHubPullRequest(
                id: 1,
                number: 1,
                title: "t",
                state: pullState,
                isDraft: draft,
                createdAt: Date(),
                updatedAt: Date(),
                mergedAt: merged ? Date() : nil,
                head: GitHubPullBranch(ref: "h", sha: "h"),
                base: GitHubPullBranch(ref: "main", sha: "b"),
                merged: merged
            ),
            projectID: 1,
            repositoryPath: "o/r",
            checks: checks,
            reviews: reviews
        )
        mergeRequest.gitHub?.mergeableState = state
        return GitHubPullRequestStatusPresentation(
            mergeRequest: mergeRequest
        )
    }

    @Test("Mergeable states read clearly")
    func verdicts() throws {
        #expect(try presentation(state: .clean).title == "Ready to merge")
        #expect(try presentation(state: .clean).tone == .good)
        #expect(try presentation(state: .dirty).title == "Has conflicts")
        #expect(try presentation(state: .dirty).tone == .bad)
        #expect(try presentation(state: .blocked).title == "Merging blocked")
        #expect(try presentation(state: .behind).title == "Behind main")
        #expect(
            try presentation(state: .unstable).title
                == "Checks not passing"
        )
        #expect(
            try presentation(state: .unknown).title
                == "Checking mergeability"
        )
        #expect(
            try presentation(state: .clean, draft: true).title == "Draft"
        )
    }

    @Test("Finished pull requests show their outcome, not a merge verdict")
    func finished() throws {
        let merged = try presentation(
            state: .unknown,
            pullState: "closed",
            merged: true
        )
        #expect(merged.title == "Merged")
        #expect(merged.rows.map(\.kind) == [.checks, .reviews])

        let closed = try presentation(state: .clean, pullState: "closed")
        #expect(closed.title == "Closed")
    }

    @Test("Checks and reviews rows reflect the facts, missing ones say so")
    func rows() throws {
        let failing = try presentation(
            state: .blocked,
            checks: .init(passed: 3, failed: 1),
            reviews: .init(
                changesRequestedBy: [.gitHubGhost]
            )
        )
        #expect(failing.rows[1].title == "1 failing")
        #expect(failing.rows[1].tone == .bad)
        #expect(failing.rows[2].title == "Changes requested")

        let unknown = try presentation(state: .clean)
        #expect(unknown.rows[1].title == "Checks unavailable")
        #expect(unknown.rows[2].title == "Reviews unavailable")

        let none = try presentation(
            state: .clean,
            checks: .init(),
            reviews: .init()
        )
        #expect(none.rows[1].title == "No checks")
        #expect(none.rows[2].title == "No reviews")
    }

    @Test("GitHub serves pull request reads, not writes or approvals")
    func horizons() {
        let manifest = GitHubProvider.manifest
        #expect(manifest.supports(.mergeRequests))
        #expect(!manifest.supports(.mergeRequestWrite))
        #expect(!manifest.supports(.mergeRequestApprovals))
        // The Home merge-request feed is served by G5's dashboard
        // loader; the write/approval seams stay closed until G6.
        #expect(manifest.supports(.homeMergeRequests))
        #expect(
            HomeModule.assignedMergeRequests.isSupported(by: manifest)
        )
        #expect(
            manifest.mergeRequestAPIAccess(.readWrite) == .readOnly
        )
        #expect(manifest.mergeRequestsTitle == "Pull Requests")

        let gitLab = GitLabProvider.manifest
        #expect(gitLab.mergeRequestAPIAccess(.readWrite) == .readWrite)
        #expect(gitLab.mergeRequestAPIAccess(.readOnly) == .readOnly)
        #expect(gitLab.supports(.mergeRequestWrite))
        #expect(gitLab.supports(.mergeRequestApprovals))
        #expect(
            HomeModule.assignedMergeRequests.isSupported(by: gitLab)
        )
        #expect(gitLab.mergeRequestsTitle == "Merge Requests")
    }
}
