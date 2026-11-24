import Foundation

// GitHub Inbox behind the existing Todos seam (G5). The Inbox UI
// speaks `GitLabTodo`; notifications map onto it, one thread per row,
// the way G1–G4 map issues and pull requests onto the work screens.

/// GitHub notifications as Todos.
nonisolated struct GitHubNotificationTodoAdapter<
    Transport: GitLabHTTPTransport
>:
    GitLabTodoLoading,
    GitLabTodoMutating,
    Sendable
{
    static var pageSize: Int { 30 }

    private let client: GitHubRESTClient<Transport>

    init(
        client: GitHubRESTClient<Transport>
    ) {
        self.client = client
    }

    // MARK: Loading

    /// `GET /notifications`. The state filter carries over:
    /// `all=true` serves the GitLab "done" list (read threads),
    /// `all=false` the pending one; type narrowing for the Issues /
    /// Merge Requests filters happens client side because the REST
    /// endpoint exposes no type parameter.
    @concurrent
    func loadTodosPage(
        state: GitLabTodoState,
        targetFilter: GitLabTodoTargetFilter,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabTodoPage
    {
        let query: [(key: String, value: String)] = [
            ("all", state == .done ? "true" : "false"),
            ("per_page", String(Self.pageSize)),
        ]

        let relativePath =
            try GitHubPagination.validatedRelativePath(
                nextPageURL,
                apiBaseURL: client.apiBaseURL
            )

        let response: GitHubRawRESTResponse
        do {
            if let relativePath {
                response = try await client.sendRaw(
                    GitHubRESTRequest<[GitHubNotification]>
                        .json(path: relativePath)
                )
            } else {
                response = try await client.sendRaw(
                    GitHubRESTRequest<[GitHubNotification]>
                        .json(
                            path: "notifications",
                            query: query
                        )
                )
            }
        } catch {
            throw .github(error)
        }

        let notifications: [GitHubNotification]
        do {
            notifications = try JSONDecoder
                .withGitHubDates()
                .decode(
                    [GitHubNotification].self,
                    from: response.body
                )
        } catch {
            throw .api(.decoding)
        }

        let todos = notifications.compactMap(
            Self.map(_:)
        )

        return GitLabTodoPage(
            todos: filter(
                todos,
                for: targetFilter
            ),
            nextPageURL: response.nextPageURL,
            // GitHub reports no total count on the list
            // endpoint; the Inbox hides it when nil.
            totalCount: nil
        )
    }

    private func filter(
        _ todos: [GitLabTodo],
        for targetFilter: GitLabTodoTargetFilter
    ) -> [GitLabTodo] {
        switch targetFilter {
        case .all:
            todos
        case .issues:
            todos.filter { $0.targetType == .issue }
        case .mergeRequests:
            todos.filter {
                $0.targetType == .mergeRequest
            }
        }
    }

    // MARK: Mutating

    /// Marking a thread read is the notification counterpart of
    /// the "mark done" action the Inbox offers on GitLab todos, so
    /// the write stays within the existing Inbox behavior:
    /// `PATCH /notifications/threads/{id}` (empty response), then
    /// the thread is read back — `GET
    /// /notifications/threads/{id}` returns the updated thread —
    /// because the mutation seam hands the completed todo back.
    @concurrent
    func markDone(
        id: Int
    ) async throws(GitLabSessionClientError)
        -> GitLabTodo
    {
        do {
            try await client.send(
                GitHubRESTRequest<Void>.action(
                    method: .patch,
                    path: "notifications/threads/\(id)"
                )
            )
            let thread = try await client.send(
                GitHubRESTRequest<GitHubNotification>
                    .json(
                        path:
                            "notifications/threads/\(id)"
                    )
            )
            guard let todo = Self.map(thread) else {
                throw GitLabSessionClientError.api(
                    .invalidResponse
                )
            }
            return todo
        } catch let error as GitHubRESTClientError {
            throw .github(error)
        } catch {
            throw .api(.invalidResponse)
        }
    }

    /// Marking everything read with `PUT /notifications`.
    @concurrent
    func markAllDone()
        async throws(GitLabSessionClientError)
    {
        do {
            try await client.send(
                GitHubRESTRequest<Void>.action(
                    method: .put,
                    path: "notifications"
                )
            )
        } catch {
            throw .github(error)
        }
    }

    /// Maps one thread onto the todo the Inbox row renders, or nil
    /// for a thread without a subject URL (nothing to show or open).
    nonisolated static func map(
        _ notification: GitHubNotification
    ) -> GitLabTodo? {
        guard let subjectURL = notification.subject.url else {
            return nil
        }

        let targetType = Self.targetType(
            for: notification.subject.type
        )
        let repository = notification.repository
        let repoPath = repository.fullName

        return GitLabTodo(
            id: notification.id,
            project: GitLabTodoProject(
                id: repository.id,
                name: repository.name,
                nameWithNamespace: repoPath,
                path: repoPath,
                pathWithNamespace: repoPath
            ),
            // Notifications carry no author; the row falls
            // back to its "Unknown author" title.
            author: nil,
            action: Self.action(
                for: notification.reason
            ),
            targetType: targetType,
            target: GitLabTodoTarget(
                // No issue/PR id: notifications carry only
                // number, title, url. `nil` keeps the
                // reconcile-by-id paths inert on GitHub.
                id: nil,
                iid: notification.subject.number,
                projectID: repository.id,
                title: notification.subject.title,
                name: nil,
                description: nil,
                state: nil
            ),
            targetURL: Self.webURL(
                from: subjectURL
            ),
            body: nil,
            state: notification.unread
                ? .pending : .done,
            createdAt: notification.updatedAt,
            updatedAt: notification.updatedAt
        )
    }

    /// `Issue`/`PullRequest` become the todo's two routable types;
    /// everything else (CheckSuite, Release, Discussion, commit,
    /// and unknown-future values) stays an unknown target, so the
    /// row falls back to the web link instead of pretending a
    /// screen exists.
    private static func targetType(
        for type: String?
    ) -> GitLabTodoTargetType {
        switch type {
        case "Issue":
            .issue
        case "PullRequest":
            .mergeRequest
        case let value?:
            .unknown(value)
        case nil:
            .unknown("")
        }
    }

    /// Reason → `GitLabTodoAction`. The reasons GitHub reports that
    /// GitLab has no equivalent for get a custom action, which the
    /// row renders capitalized like `GitLabTodoAction.unknownTitle`.
    private static func action(
        for reason: String?
    ) -> GitLabTodoAction {
        switch reason {
        case "assign":
            .assigned
        case "mention", "team_mention":
            .mentioned
        case "review_requested", "approval_requested":
            .approvalRequired
        case "ci_activity":
            .buildFailed
        case let value?:
            .unknown(value)
        case nil:
            .unknown("subscribed")
        }
    }

    /// `subject.url` points at the REST API
    /// (`api.github.com/repos/o/r/issues/N`); the fallback link
    /// must open the web page (`github.com/o/r/issues/N`), so the
    /// `/repos` prefix of the API path is dropped along with the
    /// host swap.
    private static func webURL(
        from apiURL: URL
    ) -> URL? {
        guard
            var components = URLComponents(
                url: apiURL,
                resolvingAgainstBaseURL: false
            ),
            components.host?.lowercased()
                == "api.github.com"
        else {
            return nil
        }
        components.host = "github.com"
        let path = components.percentEncodedPath
            .removingPercentEncoding ?? components.path
        if path.hasPrefix("/repos/") {
            components.percentEncodedPath =
                String(
                    path.dropFirst(
                        "/repos".count
                    )
                )
                .addingPercentEncoding(
                    withAllowedCharacters:
                        .urlPathAllowed
                ) ?? String(path.dropFirst("/repos".count))
        }
        return components.url
    }
}

/// The Inbox seam over the notification threads. Each Inbox filter
/// keeps the threads whose reason maps onto its GitLab todo action.
/// The Inbox has no paging of its own, so one load reads a few
/// `Link` pages of pending threads.
nonisolated struct GitHubInboxLoaderAdapter<
    Transport: GitLabHTTPTransport
>:
    GitLabInboxLoading,
    Sendable
{
    static var pageLimit: Int { 5 }

    private let todos: GitHubNotificationTodoAdapter<Transport>

    init(
        todos: GitHubNotificationTodoAdapter<Transport>
    ) {
        self.todos = todos
    }

    @concurrent
    func loadInboxItems(
        for filter: GitLabInboxFilter
    ) async throws(GitLabSessionClientError)
        -> [GitLabInboxItem]
    {
        var threads: [GitLabTodo] = []
        var cursor: URL?
        for _ in 0..<Self.pageLimit {
            let page = try await todos.loadTodosPage(
                state: .pending,
                targetFilter: .all,
                after: cursor
            )
            threads += page.todos
            guard let next = page.nextPageURL else {
                break
            }
            cursor = next
        }
        let items = threads
            .filter { Self.matches($0.action, filter) }
            .compactMap(GitLabInboxItem.init(todo:))
        return GitLabInboxItem.mergedSortedByUpdatedAt([items])
    }

    private static func matches(
        _ action: GitLabTodoAction,
        _ filter: GitLabInboxFilter
    ) -> Bool {
        switch filter {
        case .all:
            true
        case .assigned:
            action == .assigned
        case .mentioned:
            action == .mentioned
        case .reviewRequested:
            action == .approvalRequired
        case .buildFailed:
            action == .buildFailed
        }
    }
}
