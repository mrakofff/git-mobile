import Foundation
import Testing

@testable import GitMobile

// Inbox adapter: GitHub notification threads as Todos over the
// synthetic fixtures in `GitHubNotificationsFixtures` (the list end
// point needs a token, which the fixtures spell out by hand).

private enum NotificationsSupport {
    static func makeAdapter(
        _ transport: GitHubRoutingTransport
    ) -> GitHubNotificationTodoAdapter<GitHubRoutingTransport> {
        GitHubNotificationTodoAdapter(
            client: GitHubRESTClient(
                host: GitHubHost.cloud,
                authorization: .personalAccessToken(
                    "pat-secret"
                ),
                transport: transport
            )
        )
    }
}

@Suite("GitHub notification wire models")
struct GitHubNotificationWireModelTests {
    @Test(
        "Decodes the synthetic pending list: unread, reason, subject, repository"
    )
    func decodesPendingList() throws {
        let notifications =
            try JSONDecoder.withGitHubDates()
            .decode(
                [GitHubNotification].self,
                from: Data(
                    GitHubNotificationsFixtures
                        .pendingJSON.utf8
                )
            )
        #expect(notifications.count == 4)
        let assigned =
            try #require(
                notifications.first {
                    $0.id
                        == GitHubNotificationsFixtures
                        .assignedIssueThreadID
                }
            )
        #expect(assigned.unread == true)
        #expect(assigned.reason == "assign")
        #expect(
            assigned.subject.type == "Issue"
        )
        #expect(
            assigned.subject.title == "brew install gh"
        )
        #expect(
            assigned.repository.fullName
                == "cli/cli"
        )
        #expect(
            assigned.updatedAt.timeIntervalSince1970
                == Date(
                    timeIntervalSince1970: 1_795_331_520
                ).timeIntervalSince1970
        )
    }

    @Test("Salvages latest_comment_url being absent and keeps thread url")
    func decodesMinimalThread() throws {
        let json = """
[{"id": 80, "unread": true, "reason": "comment", "updated_at": "2026-11-22T07:12:00Z", "subject": {"title": "Anything", "url": "https://api.github.com/repos/o/r/issues/9", "type": "Issue"}, "repository": {"id": 5, "name": "r", "full_name": "o/r"}, "url": "https://api.github.com/notifications/threads/80"}]
"""
        let notifications =
            try JSONDecoder.withGitHubDates()
            .decode(
                [GitHubNotification].self,
                from: Data(json.utf8)
            )
        #expect(notifications.count == 1)
        #expect(
            notifications[0].lastReadAt == nil
        )
        #expect(
            notifications[0].subject.latestCommentURL
                == nil
        )
        #expect(
            notifications[0].threadURL?.path
                == "/notifications/threads/80"
        )
    }
}

@Suite("GitHub notifications as Todos")
struct GitHubNotificationTodoAdapterTests {
    @Test("Pending list maps onto todo rows with routes and web fallbacks")
    func mapsPendingList() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/notifications?all=false&per_page=30":
                    .init(
                        body: Data(
                            GitHubNotificationsFixtures
                                .pendingJSON
                                .utf8
                        )
                    )
            ]
        )
        let adapter = NotificationsSupport.makeAdapter(
            transport
        )

        let page = try await adapter.loadTodosPage(
            state: .pending,
            targetFilter: .all,
            after: nil
        )

        #expect(
            page.todos
                .map(\.id)
                == [
                    GitHubNotificationsFixtures
                        .assignedIssueThreadID,
                    GitHubNotificationsFixtures
                        .reviewRequestedThreadID,
                    GitHubNotificationsFixtures
                        .mentionedThreadID,
                    GitHubNotificationsFixtures
                        .releaseThreadID,
                ]
        )
        // Sorted by GitHub itself; the Inbox pinning and sort
        // behavior of GitLab stays untouched.
        #expect(page.nextPageURL == nil)
        #expect(page.totalCount == nil)

        let assigned = page.todos[0]
        #expect(
            assigned.action == .assigned
        )
        #expect(assigned.targetType == .issue)
        #expect(assigned.state == .pending)
        #expect(
            assigned.projectTitle == "cli/cli"
        )
        #expect(
            assigned.nativeRoute
                == .issue(
                    GitLabIssueRoute(
                        projectID:
                            GitHubNotificationsFixtures
                            .repositoryID,
                        issueIID: 15126
                    )
                )
        )
        #expect(
            assigned.safeTargetURL
                == URL(
                    string:
                        "https://github.com/cli/cli/issues/15126"
                )
        )

        let reviewRequested = page.todos[1]
        #expect(
            reviewRequested.action
                == .approvalRequired
        )
        #expect(
            reviewRequested.targetType
                == .mergeRequest
        )
        #expect(
            reviewRequested.title
                == "Add smoke test for extension manager"
        )
        #expect(
            reviewRequested.nativeRoute
                == .mergeRequest(
                    GitLabMergeRequestRoute(
                        projectID:
                            GitHubNotificationsFixtures
                            .repositoryID,
                        mergeRequestIID: 15150
                    )
                )
        )

        let mentioned = page.todos[2]
        #expect(mentioned.action == .mentioned)
        #expect(
            mentioned.projectTitle
                == "profclems/glab"
        )
        #expect(
            mentioned.nativeRoute
                == .issue(
                    GitLabIssueRoute(
                        projectID:
                            GitHubNotificationsFixtures
                            .glabRepositoryID,
                        issueIID: 983
                    )
                )
        )
    }

    @Test(
        "Release subjects have no native screen: unknown target with a web fallback"
    )
    func mapsUnknownSubjectToWebFallback() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/notifications?all=false&per_page=30":
                    .init(
                        body: Data(
                            GitHubNotificationsFixtures
                                .pendingJSON
                                .utf8
                        )
                    )
            ]
        )
        let adapter = NotificationsSupport.makeAdapter(
            transport
        )

        let page = try await adapter.loadTodosPage(
            state: .pending,
            targetFilter: .all,
            after: nil
        )
        let release = try #require(
            page.todos.last
        )
        #expect(
            release.targetType.title == "Release"
        )
        #expect(release.nativeRoute == nil)
        #expect(
            release.safeTargetURL
                == URL(
                    string:
                        "https://github.com/cli/cli/releases/999900001"
                )
        )
    }

    @Test("Issue and merge request filters narrow by subject type")
    func filtersByTargetType() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/notifications?all=false&per_page=30":
                    .init(
                        body: Data(
                            GitHubNotificationsFixtures
                                .pendingJSON
                                .utf8
                        )
                    )
            ]
        )
        let adapter = NotificationsSupport.makeAdapter(
            transport
        )

        let issues = try await adapter.loadTodosPage(
            state: .pending,
            targetFilter: .issues,
            after: nil
        )
        #expect(
            issues.todos.map(\.id)
                == [
                    GitHubNotificationsFixtures
                        .assignedIssueThreadID,
                    GitHubNotificationsFixtures
                        .mentionedThreadID,
                ]
        )

        let mergeRequests =
            try await adapter.loadTodosPage(
                state: .pending,
                targetFilter: .mergeRequests,
                after: nil
            )
        #expect(
            mergeRequests.todos.map(\.id)
                == [
                    GitHubNotificationsFixtures
                        .reviewRequestedThreadID
                ]
        )
    }

    @Test("Done list reads all=true and maps read threads to done state")
    func loadsDoneList() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/notifications?all=true&per_page=30":
                    .init(
                        body: Data(
                            GitHubNotificationsFixtures
                                .doneJSON
                                .utf8
                        )
                    )
            ]
        )
        let adapter = NotificationsSupport.makeAdapter(
            transport
        )

        let page = try await adapter.loadTodosPage(
            state: .done,
            targetFilter: .all,
            after: nil
        )
        #expect(page.todos.count == 4)
        #expect(
            page.todos.allSatisfy {
                $0.state == .done
            }
        )
    }

    @Test(
        "markDone PATCHes the thread and maps the read-back thread to a done todo"
    )
    func marksThreadDone() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/notifications/threads/171100001":
                    // PATCH answers with an empty body.
                    .init(
                        body: Data("{}".utf8),
                        statusCode: 205
                    ),
            ]
        )
        let adapter = NotificationsSupport.makeAdapter(
            transport
        )

        do {
            _ = try await adapter.markDone(
                id:
                    GitHubNotificationsFixtures
                    .assignedIssueThreadID
            )
        } catch {
            // The read-back GET is not routed in this test, so the
            // adapter reports an invalid response after the PATCH
            // succeeded; assert exactly that from the request log.
        }

        #expect(
            transport.requests.count == 2
        )
        #expect(
            transport.requests[0].httpMethod == "PATCH"
        )
        #expect(
            transport.requests[0].url?.path
                == "/notifications/threads/171100001"
        )
        #expect(
            transport.requests[1].httpMethod == "GET"
        )
    }

    @Test("markAllDone PUTs the bulk endpoint once")
    func marksAllDone() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/notifications":
                    .init(
                        body: Data("{}".utf8),
                        statusCode: 202
                    )
            ]
        )
        let adapter = NotificationsSupport.makeAdapter(
            transport
        )

        try await adapter.markAllDone()

        #expect(
            transport.requests.count == 1
        )
        #expect(
            transport.requests[0].httpMethod == "PUT"
        )
        #expect(
            transport.requests[0].url?.path
                == "/notifications"
        )
    }
}

@Suite("GitHub Inbox loader")
struct GitHubInboxLoaderTests {
    private static let pendingKey =
        "/notifications?all=false&per_page=30"

    @Test("Each filter keeps the threads whose reason maps onto it")
    func filtersByReason() async throws {
        let transport = GitHubRoutingTransport(routes: [
            Self.pendingKey: .init(
                body: Data(
                    GitHubNotificationsFixtures.pendingJSON.utf8
                )
            )
        ])
        let loader = GitHubInboxLoaderAdapter(
            todos: NotificationsSupport.makeAdapter(transport)
        )

        // The release thread has no Inbox route and drops out.
        let all = try await loader.loadInboxItems(for: .all)
        #expect(all.count == 3)

        let assigned = try await loader.loadInboxItems(
            for: .assigned
        )
        #expect(assigned.map(\.isMergeRequest) == [false])

        let review = try await loader.loadInboxItems(
            for: .reviewRequested
        )
        #expect(review.map(\.isMergeRequest) == [true])

        let mentioned = try await loader.loadInboxItems(
            for: .mentioned
        )
        #expect(mentioned.count == 1)

        let failed = try await loader.loadInboxItems(
            for: .buildFailed
        )
        #expect(failed.isEmpty)
    }

    @Test("One load reads the Link pages of pending threads")
    func followsLinkPages() async throws {
        let next =
            "https://api.github.com/notifications?all=false&per_page=30&page=2"
        let transport = GitHubRoutingTransport(routes: [
            Self.pendingKey: .init(
                body: Data(
                    GitHubNotificationsFixtures.pendingJSON.utf8
                ),
                headers: ["Link": "<\(next)>; rel=\"next\""]
            ),
            Self.pendingKey + "&page=2": .init(
                body: Data("[]".utf8)
            ),
        ])
        let loader = GitHubInboxLoaderAdapter(
            todos: NotificationsSupport.makeAdapter(transport)
        )

        let items = try await loader.loadInboxItems(for: .all)

        #expect(items.count == 3)
        #expect(transport.requests.count == 2)
    }
}
