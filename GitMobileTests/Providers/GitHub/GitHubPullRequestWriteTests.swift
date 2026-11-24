import Foundation
import Testing

@testable import GitMobile

@Suite("GitHub pull request writes")
struct GitHubPullRequestWriteTests {
    private typealias Transport = GitHubRoutingTransport

    private static let projectID = 12_888_993
    private static let basePath = "/repos/home-assistant/core"
    private static let pullPath = basePath + "/pulls/7"
    private static let route = GitLabMergeRequestRoute(
        projectID: projectID,
        mergeRequestIID: 7
    )

    private static func pullJSON(state: String = "open") -> Data {
        Data(
            """
            {"id": 700001, "number": 7, "title": "Fix leak", "body": "",
             "state": "\(state)", "draft": false,
             "user": {"id": 1, "login": "octocat"}, "labels": [], "assignees": [],
             "requested_reviewers": [],
             "created_at": "2026-11-20T10:00:00Z",
             "updated_at": "2026-11-20T10:00:00Z", "closed_at": null, "merged_at": null,
             "html_url": "https://github.com/home-assistant/core/pull/7",
             "head": {"ref": "fix", "sha": "headsha000", "label": "o:fix", "repo": {"id": 1, "full_name": "home-assistant/core"}},
             "base": {"ref": "main", "sha": "basesha000", "label": "o:main", "repo": {"id": 1, "full_name": "home-assistant/core"}},
             "merged": null, "mergeable": null, "mergeable_state": null}
            """.utf8
        )
    }

    private static func reviewJSON(
        id: Int,
        userID: Int,
        state: String
    ) -> Data {
        Data(
            """
            {"id": \(id), "user": {"id": \(userID), "login": "u\(userID)"},
             "body": "", "state": "\(state)", "submitted_at": "2026-11-21T10:00:00Z"}
            """.utf8
        )
    }

    private static func reviewsListJSON(_ reviews: [Data]) -> Data {
        let list = reviews
            .map { String(decoding: $0, as: UTF8.self) }
            .joined(separator: ",")
        return Data(("[" + list + "]").utf8)
    }

    private static func conversationCommentJSON(id: Int, body: String) -> Data {
        Data(
            """
            {"id": \(id), "body": "\(body)", "user": {"id": 1, "login": "octocat"},
             "created_at": "2026-11-20T10:00:00Z", "updated_at": "2026-11-20T10:00:00Z"}
            """.utf8
        )
    }

    private static func reviewCommentJSON(
        id: Int,
        body: String,
        line: Int,
        side: String
    ) -> Data {
        Data(
            """
            {"id": \(id), "pull_request_review_id": null, "diff_hunk": null,
             "path": "Sources/App.swift", "commit_id": "headsha000",
             "original_commit_id": null, "user": {"id": 1, "login": "octocat"},
             "body": "\(body)", "created_at": "2026-11-20T10:00:00Z",
             "updated_at": "2026-11-20T10:00:00Z", "in_reply_to_id": null,
             "line": \(line), "original_line": null, "side": "\(side)"}
            """.utf8
        )
    }

    private static func makeClient(
        _ transport: Transport
    ) -> GitHubRESTClient<Transport> {
        GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport
        )
    }

    private static func makeResolver(
        _ client: GitHubRESTClient<Transport>
    ) -> GitHubRepositoryPathResolver<Transport> {
        let resolver = GitHubRepositoryPathResolver(client: client)
        resolver.remember(
            repositoryID: projectID,
            fullPath: "home-assistant/core"
        )
        return resolver
    }

    private static func makeService(
        _ transport: Transport
    ) -> GitHubPullRequestWriteService<Transport> {
        let client = makeClient(transport)
        return GitHubPullRequestWriteService(
            client: client,
            resolver: makeResolver(client),
            currentUserID: 5
        )
    }

    private static func jsonBody(
        _ request: URLRequest?
    ) throws -> [String: Any] {
        let data = try #require(request?.httpBody)
        return try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
    }

    @Test("Approving POSTs an APPROVE review for the confirmed head")
    func approves() async throws {
        let transport = Transport(routes: [
            Self.pullPath: .init(body: Self.pullJSON()),
            // The POST answers with the created review (not read by
            // the adapter); the re-read afterwards GETs the list.
            Self.pullPath + "/reviews": .init(
                body: Self.reviewJSON(id: 1, userID: 5, state: "APPROVED")
            ),
            Self.pullPath + "/reviews?per_page=100": .init(
                body: Self.reviewsListJSON([
                    Self.reviewJSON(id: 1, userID: 5, state: "APPROVED"),
                ])
            ),
        ])
        let service = Self.makeService(transport)

        let summary = try await service.approve(
            at: Self.route,
            sha: "headsha000"
        )

        #expect(summary.userHasApproved == true)
        #expect(summary.userCanApprove == true)
        let post = transport.requests.first
        #expect(post?.httpMethod == "POST")
        #expect(post?.url?.path == Self.pullPath + "/reviews")
        let body = try Self.jsonBody(post)
        #expect(body["event"] as? String == "APPROVE")
        #expect(body["commit_id"] as? String == "headsha000")
        let reread = try #require(transport.requests.dropFirst().first)
        #expect(reread.httpMethod == "GET")
        #expect(reread.url?.path == Self.pullPath + "/reviews")
    }

    @Test("Unapproving dismisses the current user's approved review")
    func unapproves() async throws {
        let transport = Transport(routes: [
            Self.pullPath + "/reviews?per_page=100": .init(
                body: Self.reviewsListJSON([
                    Self.reviewJSON(id: 3, userID: 5, state: "APPROVED"),
                ])
            ),
            Self.pullPath + "/reviews/3/dismissals": .init(
                body: Self.reviewJSON(id: 3, userID: 5, state: "DISMISSED")
            ),
        ])
        let service = Self.makeService(transport)

        _ = try await service.unapprove(at: Self.route)

        // GET the review list, then PUT the dismissal; the adapter
        // finishes with a summary re-read.
        let dismissal = try #require(transport.requests.dropLast().last)
        #expect(dismissal.httpMethod == "PUT")
        #expect(
            dismissal.url?.path
                == Self.pullPath + "/reviews/3/dismissals"
        )
        let body = try Self.jsonBody(dismissal)
        #expect(body["event"] as? String == "DISMISS")
        #expect(
            (body["message"] as? String)?.isEmpty == false
        )
    }

    @Test("Unapproving without a standing approval is a 409 conflict")
    func unapproveWithoutApprovalConflicts() async throws {
        let transport = Transport(routes: [
            Self.pullPath + "/reviews?per_page=100": .init(
                body: Self.reviewsListJSON([])
            ),
        ])
        let service = Self.makeService(transport)

        await #expect(throws: ProviderError.self) {
            try await service.unapprove(at: Self.route)
        }
        #expect(transport.requests.count == 1)
    }

    @Test("Merging PUTs the default merge method and re-reads the pull request")
    func merges() async throws {
        let transport = Transport(routes: [
            Self.pullPath: .init(body: Self.pullJSON()),
            Self.pullPath + "/merge": .init(
                body: Data(
                    #"{"merged": true, "sha": "headsha000", "message": "Pull request successfully merged"}"#
                        .utf8
                )
            ),
        ])
        let service = Self.makeService(transport)

        let merged = try await service.merge(
            at: Self.route,
            sha: "headsha000",
            action: .mergeNow
        )

        #expect(merged.iid == 7)
        let put = transport.requests.first
        #expect(put?.httpMethod == "PUT")
        #expect(put?.url?.path == Self.pullPath + "/merge")
        let body = try Self.jsonBody(put)
        #expect(body["merge_method"] as? String == "merge")
        #expect(body["sha"] as? String == "headsha000")
        let rereread = try #require(transport.requests.last)
        #expect(rereread.httpMethod == "GET")
        #expect(rereread.url?.path == Self.pullPath)
    }

    @Test("Auto-merge is rejected without a request")
    func rejectsAutoMerge() async throws {
        let transport = Transport(routes: [:])
        let service = Self.makeService(transport)

        do {
            _ = try await service.merge(
                at: Self.route,
                sha: "headsha000",
                action: .autoMerge
            )
            Issue.record("Expected auto-merge to fail")
        } catch {}
        #expect(transport.requests.isEmpty)
    }

    @Test("Approval summary folds each user's latest review into a verdict")
    func foldsLatestReviewPerUser() {
        let approve = GitHubPullReview(
            id: 1,
            user: GitHubIssueUser(id: 5, login: "me"),
            state: "APPROVED"
        )
        let requestChanges = GitHubPullReview(
            id: 2,
            user: GitHubIssueUser(id: 5, login: "me"),
            state: "CHANGES_REQUESTED"
        )
        let reApprove = GitHubPullReview(
            id: 3,
            user: GitHubIssueUser(id: 5, login: "me"),
            state: "APPROVED"
        )
        let otherUser = GitHubPullReview(
            id: 4,
            user: GitHubIssueUser(id: 9, login: "them"),
            state: "APPROVED"
        )

        let summary = GitHubPullReviewSummary.approvals(
            reviews: [approve, requestChanges, reApprove, otherUser],
            currentUserID: 5
        )

        #expect(summary.userHasApproved == true)
        #expect(summary.approvedBy.count == 2)
        #expect(summary.approvalsRequired == nil)
    }

    @Test("The review bar gate is served by the manifest")
    func reviewBarGateIsDeclared() {
        #expect(GitHubProvider.manifest.supports(.mergeRequestWrite))
        #expect(GitHubProvider.manifest.supports(.mergeRequestApprovals))
    }
}

@Suite("GitHub pull request comment writes")
struct GitHubPullCommentWriteTests {
    private typealias Transport = GitHubRoutingTransport

    private static let projectID = 12_888_993
    private static let basePath = "/repos/home-assistant/core"
    private static let route = GitLabMergeRequestRoute(
        projectID: projectID,
        mergeRequestIID: 7
    )
    private static func version() throws -> GitLabMergeRequestDiffVersionIdentity {
        try #require(
            GitLabMergeRequestDiffVersionIdentity(
                baseSHA: "basesha000",
                startSHA: "basesha000",
                headSHA: "headsha000"
            )
        )
    }

    private static func additionPosition() throws -> GitLabDiffLinePosition {
        try #require(
            GitLabDiffLinePosition(
                version: try version(),
                oldPath: "Sources/App.swift",
                newPath: "Sources/App.swift",
                oldLine: nil,
                newLine: 12
            )
        )
    }

    private static func deletionPosition() throws -> GitLabDiffLinePosition {
        try #require(
            GitLabDiffLinePosition(
                version: try version(),
                oldPath: "Sources/Old.swift",
                newPath: "Sources/Old.swift",
                oldLine: 4,
                newLine: nil
            )
        )
    }

    private static func makeAdapter(
        _ transport: Transport
    ) -> GitHubIssueCommentAdapter<Transport> {
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport
        )
        let resolver = GitHubRepositoryPathResolver(client: client)
        resolver.remember(
            repositoryID: projectID,
            fullPath: "home-assistant/core"
        )
        return GitHubIssueCommentAdapter(
            client: client,
            resolver: resolver
        )
    }

    private static func jsonBody(
        _ request: URLRequest?
    ) throws -> [String: Any] {
        let data = try #require(request?.httpBody)
        return try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
    }

    private static func conversationCommentJSON(id: Int) -> Data {
        Data(
            """
            {"id": \(id), "body": "Ship it", "user": {"id": 1, "login": "octocat"},
             "created_at": "2026-11-20T10:00:00Z", "updated_at": "2026-11-20T10:00:00Z"}
            """.utf8
        )
    }

    private static func reviewCommentJSON(
        id: Int,
        line: Int,
        side: String
    ) -> Data {
        Data(
            """
            {"id": \(id), "pull_request_review_id": 77, "diff_hunk": null,
             "path": "Sources/App.swift", "commit_id": "headsha000",
             "original_commit_id": null, "user": {"id": 1, "login": "octocat"},
             "body": "Rename this", "created_at": "2026-11-20T10:00:00Z",
             "updated_at": "2026-11-20T10:00:00Z", "in_reply_to_id": null,
             "line": \(line), "original_line": null, "side": "\(side)"}
            """.utf8
        )
    }

    @Test("A PR conversation comment goes through the shared issue endpoint")
    func createsConversationComment() async throws {
        let transport = Transport(routes: [
            Self.basePath + "/issues/7/comments": .init(
                body: Self.conversationCommentJSON(id: 55),
                statusCode: 201
            ),
        ])
        let adapter = Self.makeAdapter(transport)

        let discussion = try await adapter.createDiscussion(
            for: .mergeRequest(Self.route),
            body: try GitLabDiscussionCommentBody("Ship it")
        )

        #expect(discussion.individualNote)
        #expect(discussion.id == "comment-55")
        #expect(discussion.notes.first?.noteableType == "MergeRequest")
        let request = transport.requests.first
        #expect(request?.httpMethod == "POST")
        #expect(
            request?.url?.path == Self.basePath + "/issues/7/comments"
        )
    }

    @Test("A diff comment anchors additions RIGHT and deletions LEFT")
    func anchorsDiffComments() async throws {
        let transport = Transport(routes: [
            Self.basePath + "/pulls/7/comments": .init(
                body: Self.reviewCommentJSON(id: 88, line: 12, side: "RIGHT"),
                statusCode: 201
            ),
        ])
        let adapter = Self.makeAdapter(transport)

        let addition = try await adapter.createDiffDiscussion(
            for: Self.route,
            body: try GitLabDiscussionCommentBody("Rename this"),
            position: try Self.additionPosition()
        )

        #expect(addition.id == "thread-88")
        let note = try #require(addition.notes.first)
        let notePosition = try #require(note.position)
        let expectedVersion = try Self.version()
        #expect(notePosition.versionIdentity == expectedVersion)
        #expect(notePosition.newLine == 12)
        #expect(notePosition.oldLine == nil)
        let request = transport.requests.first
        #expect(request?.httpMethod == "POST")
        #expect(
            request?.url?.path == Self.basePath + "/pulls/7/comments"
        )
        let body = try Self.jsonBody(request)
        #expect(body["path"] as? String == "Sources/App.swift")
        #expect(body["line"] as? Int == 12)
        #expect(body["side"] as? String == "RIGHT")
        #expect(body["commit_id"] as? String == "headsha000")

        // A deletion (oldLine only) anchors on the LEFT side.
        _ = try await adapter.createDiffDiscussion(
            for: Self.route,
            body: try GitLabDiscussionCommentBody("Removed"),
            position: try Self.deletionPosition()
        )
        let deletion = try #require(transport.requests.last)
        let deletionBody = try Self.jsonBody(deletion)
        #expect(deletionBody["side"] as? String == "LEFT")
        #expect(deletionBody["line"] as? Int == 4)
        #expect(deletionBody["path"] as? String == "Sources/Old.swift")
    }

    @Test("Replies land on the thread root through the reply endpoint")
    func repliesToThreadRoot() async throws {
        let transport = Transport(routes: [
            Self.basePath + "/pulls/7/comments/88/replies": .init(
                body: Data(
                    #"{"id": 89, "pull_request_review_id": 77, "path": "Sources/App.swift", "user": {"id": 1, "login": "octocat"}, "body": "Done", "created_at": "2026-11-21T10:00:00Z", "updated_at": "2026-11-21T10:00:00Z", "in_reply_to_id": 88, "line": 12, "side": "RIGHT"}"#
                        .utf8
                ),
                statusCode: 201
            ),
        ])
        let adapter = Self.makeAdapter(transport)

        let note = try await adapter.reply(
            to: "thread-88",
            in: .mergeRequest(Self.route),
            body: try GitLabDiscussionCommentBody("Done")
        )

        #expect(note.id == 89)
        let request = transport.requests.first
        #expect(request?.httpMethod == "POST")
        #expect(
            request?.url?.path
                == Self.basePath + "/pulls/7/comments/88/replies"
        )
    }

    @Test("Thread notes edit and delete as review comments, notes as issue comments")
    func routesEditsByDiscussionShape() async throws {
        let transport = Transport(routes: [
            Self.basePath + "/pulls/comments/89": .init(
                body: Self.reviewCommentJSON(id: 89, line: 12, side: "RIGHT")
            ),
            Self.basePath + "/issues/comments/55": .init(
                body: Self.conversationCommentJSON(id: 55)
            ),
        ])
        let adapter = Self.makeAdapter(transport)

        let threadNote = try await adapter.updateNote(
            89,
            in: "thread-88",
            for: .mergeRequest(Self.route),
            body: try GitLabDiscussionCommentBody("Edited")
        )
        let conversationNote = try await adapter.updateNote(
            55,
            in: "comment-55",
            for: .mergeRequest(Self.route),
            body: try GitLabDiscussionCommentBody("Edited")
        )

        #expect(threadNote.id == 89)
        #expect(conversationNote.id == 55)
        try await adapter.deleteNote(
            89,
            in: "thread-88",
            for: .mergeRequest(Self.route)
        )
        #expect(transport.requests.last?.url?.path == Self.basePath + "/pulls/comments/89")
    }
}
