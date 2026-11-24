import Foundation
import Testing

@testable import GitMobile

@Suite("GitHub issue writes")
struct GitHubIssueWriteTests {
    private typealias Transport = GitHubRoutingTransport

    private static let projectID = 12_888_993
    private static let basePath = "/repos/home-assistant/core"
    private static let issuePath = basePath + "/issues/7"
    private static let route = GitLabIssueRoute(
        projectID: projectID,
        issueIID: 7
    )

    private static func issueJSON(
        title: String = "Crash on launch",
        state: String,
        stateReason: String? = nil
    ) -> Data {
        let reason = stateReason.map { "\"\($0)\"" } ?? "null"
        return Data(
            """
            {"id": 900001, "number": 7, "title": "\(title)", "body": "Steps",
             "state": "\(state)", "state_reason": \(reason),
             "user": {"id": 1, "login": "octocat"}, "labels": [], "assignees": [],
             "comments": 0, "created_at": "2026-11-20T10:00:00Z",
             "updated_at": "2026-11-20T10:00:00Z",
             "html_url": "https://github.com/home-assistant/core/issues/7"}
            """.utf8
        )
    }

    private static func commentJSON(id: Int, body: String) -> Data {
        Data(
            """
            {"id": \(id), "body": "\(body)", "user": {"id": 1, "login": "octocat"},
             "created_at": "2026-11-20T10:00:00Z", "updated_at": "2026-11-20T10:00:00Z"}
            """.utf8
        )
    }

    private static func reactionJSON(id: Int, content: String) -> Data {
        Data(
            """
            {"id": \(id), "content": "\(content)", "user": {"id": 1, "login": "octocat"},
             "created_at": "2026-11-20T10:00:00Z"}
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

    private static func jsonBody(
        _ request: URLRequest?
    ) throws -> [String: Any] {
        let data = try #require(request?.httpBody)
        return try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
    }

    @Test("Creating an issue POSTs title, body and labels and maps the result")
    func createsIssue() async throws {
        let transport = Transport(routes: [
            Self.basePath + "/issues": .init(
                body: Self.issueJSON(state: "open"),
                statusCode: 201
            ),
        ])
        let client = Self.makeClient(transport)
        let adapter = GitHubIssueCreationAdapter(
            client: client,
            resolver: Self.makeResolver(client)
        )

        let issue = try await adapter.createIssue(
            try GitLabIssueCreationInput(
                projectID: Self.projectID,
                title: "Crash on launch",
                description: "Steps",
                labelNames: ["bug"]
            )
        )

        #expect(issue.iid == 7)
        #expect(issue.state == "opened")
        #expect(issue.projectID == Self.projectID)
        let request = transport.requests.first
        #expect(request?.httpMethod == "POST")
        let body = try Self.jsonBody(request)
        #expect(body["title"] as? String == "Crash on launch")
        #expect(body["body"] as? String == "Steps")
        #expect(body["labels"] as? [String] == ["bug"])
        #expect(body["milestone"] == nil)
    }

    @Test("Verifying a restored draft reads the repository by id")
    func verifiesProjectByID() async throws {
        let transport = Transport(routes: [
            "/repositories/\(Self.projectID)": .init(
                body: Data(
                    """
                    {"id": 12888993, "name": "core", "full_name": "home-assistant/core",
                     "owner": {"id": 1, "login": "home-assistant"},
                     "private": false, "html_url": "https://github.com/home-assistant/core",
                     "stargazers_count": 24000, "default_branch": "dev",
                     "has_issues": true, "archived": false, "fork": false}
                    """.utf8
                )
            ),
        ])
        let client = Self.makeClient(transport)
        let adapter = GitHubIssueCreationAdapter(
            client: client,
            resolver: Self.makeResolver(client)
        )

        let project = try await adapter.loadProject(projectID: Self.projectID)

        #expect(project.id == Self.projectID)
        #expect(project.pathWithNamespace == "home-assistant/core")
    }

    @Test("Closing an issue PATCHes state and a completed reason")
    func closesIssue() async throws {
        let transport = Transport(routes: [
            Self.issuePath: .init(
                body: Self.issueJSON(state: "closed", stateReason: "completed")
            ),
        ])
        let client = Self.makeClient(transport)
        let adapter = GitHubIssueStatusAdapter(
            client: client,
            resolver: Self.makeResolver(client)
        )
        let baseline = GitLabIssueStatusSnapshot(
            projectPath: "home-assistant/core",
            workItemID: "900001",
            issueIID: 7,
            state: .open,
            updatedAt: Date(timeIntervalSince1970: 0),
            lockVersion: 0,
            currentStatus: GitHubIssueStateStatus.open,
            allowedStatuses: [
                GitHubIssueStateStatus.open,
                GitHubIssueStateStatus.closed,
            ],
            canUpdate: true
        )

        let outcome = try await adapter.updateStatus(
            from: baseline,
            to: GitHubIssueStateStatus.closed
        )

        guard case let .updated(result) = outcome else {
            Issue.record("Expected an updated outcome, got \(outcome)")
            return
        }
        #expect(result.state == .closed)
        let request = transport.requests.first
        #expect(request?.httpMethod == "PATCH")
        #expect(request?.url?.path == Self.issuePath)
        let body = try Self.jsonBody(request)
        #expect(body["state"] as? String == "closed")
        #expect(body["state_reason"] as? String == "completed")
    }

    @Test("Selecting the current status is rejected without a request")
    func rejectsCurrentStatus() async throws {
        let transport = Transport(routes: [:])
        let client = Self.makeClient(transport)
        let adapter = GitHubIssueStatusAdapter(
            client: client,
            resolver: Self.makeResolver(client)
        )
        let baseline = GitLabIssueStatusSnapshot(
            projectPath: "home-assistant/core",
            workItemID: "900001",
            issueIID: 7,
            state: .open,
            updatedAt: Date(timeIntervalSince1970: 0),
            lockVersion: 0,
            currentStatus: GitHubIssueStateStatus.open,
            allowedStatuses: [
                GitHubIssueStateStatus.open,
                GitHubIssueStateStatus.closed,
            ],
            canUpdate: true
        )

        let outcome = try await adapter.updateStatus(
            from: baseline,
            to: GitHubIssueStateStatus.open
        )

        #expect(outcome == .rejected)
        #expect(transport.requests.isEmpty)
    }

    @Test("Comments are created, edited and deleted through their own endpoints")
    func writesComments() async throws {
        let transport = Transport(routes: [
            Self.issuePath + "/comments": .init(
                body: Self.commentJSON(id: 55, body: "Looks good"),
                statusCode: 201
            ),
            Self.basePath + "/issues/comments/55": .init(
                body: Self.commentJSON(id: 55, body: "Edited")
            ),
        ])
        let client = Self.makeClient(transport)
        let adapter = GitHubIssueCommentAdapter(
            client: client,
            resolver: Self.makeResolver(client)
        )
        let resource = GitLabDiscussionResource.issue(Self.route)

        let created = try await adapter.createDiscussion(
            for: resource,
            body: try GitLabDiscussionCommentBody("Looks good")
        )
        let edited = try await adapter.updateNote(
            55,
            in: "55",
            for: resource,
            body: try GitLabDiscussionCommentBody("Edited")
        )
        try await adapter.deleteNote(55, in: "55", for: resource)

        #expect(created.id == "55")
        #expect(edited.body == "Edited")
        #expect(
            transport.requests.map(\.httpMethod) == ["POST", "PATCH", "DELETE"]
        )
        #expect(transport.requests[0].url?.path == Self.issuePath + "/comments")
        #expect(transport.requests[1].url?.path == Self.basePath + "/issues/comments/55")
        #expect(transport.requests[2].url?.path == Self.basePath + "/issues/comments/55")
        #expect(try Self.jsonBody(transport.requests[0])["body"] as? String == "Looks good")
    }

    @Test("Reactions map picker names to GitHub content and delete by reaction id")
    func writesReactions() async throws {
        let transport = Transport(routes: [
            Self.issuePath + "/reactions": .init(
                body: Self.reactionJSON(id: 900, content: "+1"),
                statusCode: 201
            ),
            Self.basePath + "/issues/comments/55/reactions": .init(
                body: Self.reactionJSON(id: 901, content: "heart")
            ),
            Self.issuePath + "/reactions/900": .init(
                body: Data(),
                statusCode: 204
            ),
        ])
        let client = Self.makeClient(transport)
        let loader = GitHubReactionService(
            store: GitHubReactionRollupStore(),
            client: client,
            resolver: Self.makeResolver(client)
        )

        let issueAward = try await loader.addReaction(
            named: "thumbsup",
            to: .resource(.issue(Self.route))
        )
        // A reaction the user already added answers 200 with the same object.
        let commentAward = try await loader.addReaction(
            named: "heart",
            to: .note(id: 55, in: .issue(Self.route))
        )
        try await loader.removeReaction(
            awardID: issueAward.id,
            from: .resource(.issue(Self.route))
        )

        #expect(issueAward.id == 900)
        #expect(issueAward.name == "thumbsup")
        #expect(commentAward.name == "heart")
        #expect(transport.requests.map(\.httpMethod) == ["POST", "POST", "DELETE"])
        #expect(try Self.jsonBody(transport.requests[0])["content"] as? String == "+1")
        #expect(try Self.jsonBody(transport.requests[1])["content"] as? String == "heart")
        #expect(transport.requests[2].url?.path == Self.issuePath + "/reactions/900")
    }

    @Test("Editing only the title sends only the title")
    func editsTitleOnly() async throws {
        let transport = Transport(routes: [
            Self.issuePath: .init(
                body: Self.issueJSON(title: "Renamed", state: "open")
            ),
        ])
        let client = Self.makeClient(transport)
        let adapter = GitHubIssueEditAdapter(
            client: client,
            resolver: Self.makeResolver(client)
        )

        let result = try await adapter.update(
            .issue(Self.route),
            changes: try GitLabResourceEditChanges(title: "Renamed")
        )

        guard case let .issue(issue) = result else {
            Issue.record("Expected an issue result, got \(result)")
            return
        }
        #expect(issue.title == "Renamed")
        let request = transport.requests.first
        #expect(request?.httpMethod == "PATCH")
        #expect(Set(try Self.jsonBody(request).keys) == ["title"])
    }
}
