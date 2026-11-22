import Foundation
import os

// GitHub Issues (read) behind the existing issue/discussion seams.
// The issue UI speaks `GitLabIssue` / `GitLabDiscussion`; these
// adapters map GitHub payloads onto them instead of renaming the
// GitLab-named types.

// MARK: - Markdown body

/// GitHub issue bodies usually embed pasted images as raw
/// `<img src=… alt=…>` tags, which the shared Markdown renderer shows
/// as literal text. They are rewritten to `![alt](src)` (HTTPS only,
/// fenced code left untouched) before rendering.
nonisolated enum GitHubMarkdownBody {
    private static let tagExpression = try! NSRegularExpression(
        pattern: #"<img\b[^>]*>"#,
        options: [.caseInsensitive]
    )

    static func normalized(_ body: String?) -> String? {
        guard let body, body.localizedCaseInsensitiveContains("<img") else {
            return body
        }
        var insideFence = false
        return body
            .split(
                separator: "\n",
                omittingEmptySubsequences: false
            )
            .map { line -> String in
                if line.trimmingCharacters(in: .whitespaces)
                    .hasPrefix("```")
                {
                    insideFence.toggle()
                    return String(line)
                }
                return insideFence
                    ? String(line)
                    : rewriteImageTags(in: String(line))
            }
            .joined(separator: "\n")
    }

    private static func rewriteImageTags(in line: String) -> String {
        var result = line
        let matches = tagExpression.matches(
            in: line,
            range: NSRange(line.startIndex..., in: line)
        )
        for match in matches.reversed() {
            guard
                let range = Range(match.range, in: result),
                let source = attribute("src", in: String(result[range])),
                let url = URL(string: source),
                url.scheme?.lowercased() == "https"
            else {
                continue
            }
            let alt = (attribute("alt", in: String(result[range])) ?? "")
                .replacingOccurrences(of: "[", with: "")
                .replacingOccurrences(of: "]", with: "")
            let destination = source
                .replacingOccurrences(of: " ", with: "%20")
                .replacingOccurrences(of: "(", with: "%28")
                .replacingOccurrences(of: ")", with: "%29")
            result.replaceSubrange(range, with: "![\(alt)](\(destination))")
        }
        return result
    }

    private static func attribute(
        _ name: String,
        in tag: String
    ) -> String? {
        guard
            let expression = try? NSRegularExpression(
                pattern: #"(?i)\b"# + name + #"\s*=\s*(["'])(.*?)\1"#
            ),
            let match = expression.firstMatch(
                in: tag,
                range: NSRange(tag.startIndex..., in: tag)
            ),
            let range = Range(match.range(at: 2), in: tag)
        else {
            return nil
        }
        return String(tag[range])
    }
}

// MARK: - Value mappings

nonisolated extension GitLabAPIUser {
    /// Maps a GitHub `simple-user`. GitHub embeds no profile `name`
    /// in issue payloads, so the login is the display name.
    init(_ user: GitHubIssueUser) {
        self.init(
            id: user.id,
            username: user.login,
            name: "",
            avatarURL: user.avatarURL,
            webURL: user.htmlURL
        )
    }

    /// Stand-in for the `null` author GitHub reports for deleted
    /// accounts.
    static let gitHubGhost = GitLabAPIUser(
        id: 0,
        username: "ghost",
        name: "Deleted user",
        avatarURL: nil,
        webURL: nil
    )
}

nonisolated extension GitLabIssueStateReason {
    init?(gitHubStateReason: String?) {
        switch gitHubStateReason {
        case "completed":
            self = .completed
        case "not_planned":
            self = .notPlanned
        case "reopened":
            self = .reopened
        default:
            return nil
        }
    }
}

nonisolated extension GitLabIssue {
    /// `projectID` is the repository id and `repositoryPath` its
    /// `owner/name`: issue payloads carry neither as plain fields.
    init(
        _ issue: GitHubIssue,
        projectID: Int,
        repositoryPath: String
    ) {
        self.init(
            id: issue.id,
            iid: issue.number,
            projectID: projectID,
            title: issue.title,
            description: GitHubMarkdownBody.normalized(issue.body),
            state: Self.gitLabState(for: issue.state),
            confidential: false,
            labels: issue.labels.map(\.name),
            author: issue.user.map(GitLabAPIUser.init)
                ?? .gitHubGhost,
            assignees: issue.assignees.map(GitLabAPIUser.init),
            milestone: issue.milestone.map(
                GitLabIssueMilestone.init
            ),
            iteration: nil,
            dueDate: nil,
            userNotesCount: issue.comments,
            createdAt: issue.createdAt,
            updatedAt: issue.updatedAt,
            closedAt: issue.closedAt,
            webURL: issue.htmlURL,
            references: GitLabIssueReferences(
                short: "#\(issue.number)",
                relative: "#\(issue.number)",
                full: "\(repositoryPath)#\(issue.number)"
            ),
            stateReason: GitLabIssueStateReason(
                gitHubStateReason: issue.stateReason
            )
        )
    }

    /// GitHub says `open`; the issue UI keys on GitLab's `opened`.
    /// Unknown values pass through and render as "unknown".
    private static func gitLabState(
        for gitHubState: String
    ) -> String {
        switch gitHubState {
        case "open":
            "opened"
        default:
            gitHubState
        }
    }
}

nonisolated extension GitLabIssueMilestone {
    init(_ milestone: GitHubMilestone) {
        self.init(
            id: milestone.id,
            iid: milestone.number,
            title: milestone.title,
            state: milestone.state == "open"
                ? "active"
                : milestone.state,
            startDate: nil,
            dueDate: milestone.dueOn.map(Self.dueDateString)
        )
    }

    private static func dueDateString(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = calendar.dateComponents(
            [.year, .month, .day],
            from: date
        )
        return String(
            format: "%04d-%02d-%02d",
            parts.year ?? 1970,
            parts.month ?? 1,
            parts.day ?? 1
        )
    }
}

nonisolated extension GitLabDiscussion {
    /// GitHub issue comments are flat: each one becomes a
    /// single-note "individual" discussion.
    init(
        _ comment: GitHubIssueComment,
        route: GitLabIssueRoute
    ) {
        self.init(
            id: String(comment.id),
            individualNote: true,
            notes: [
                GitLabDiscussionNote(
                    id: comment.id,
                    type: nil,
                    body: GitHubMarkdownBody.normalized(comment.body) ?? "",
                    author: comment.user.map(GitLabAPIUser.init)
                        ?? .gitHubGhost,
                    createdAt: comment.createdAt,
                    updatedAt: comment.updatedAt,
                    system: false,
                    // The comment payload has no numeric noteable
                    // id; nothing reads it for GitHub.
                    noteableID: route.issueIID,
                    noteableType: "Issue",
                    projectID: route.projectID,
                    noteableIID: route.issueIID,
                    confidential: nil,
                    internalNote: nil,
                    resolvable: false,
                    resolved: false,
                    resolvedBy: nil,
                    resolvedAt: nil,
                    position: nil
                )
            ]
        )
    }
}

// MARK: - Paging

extension GitHubRESTClient {
    /// One Link-paginated list page: first page from `path`/`query`,
    /// continuation pages from the validated `next` URL.
    @concurrent
    func loadListPage<Item: Decodable & Sendable>(
        _ itemType: Item.Type,
        path: String,
        query: [(key: String, value: String)],
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> (items: [Item], nextPageURL: URL?)
    {
        let relativePath =
            try GitHubPagination.validatedRelativePath(
                nextPageURL,
                apiBaseURL: apiBaseURL
            )

        let response: GitHubRawRESTResponse
        do {
            if let relativePath {
                response = try await sendRaw(
                    GitHubRESTRequest<[Item]>.json(
                        path: relativePath
                    )
                )
            } else {
                response = try await sendRaw(
                    GitHubRESTRequest<[Item]>.json(
                        path: path,
                        query: query
                    )
                )
            }
        } catch {
            throw .github(error)
        }

        do {
            return (
                try JSONDecoder.withGitHubDates().decode(
                    [Item].self,
                    from: response.body
                ),
                response.nextPageURL
            )
        } catch {
            throw .api(.decoding)
        }
    }
}

nonisolated func gitHubRepositoryAPIPath(
    _ fullPath: String
) -> String {
    "repos/"
        + fullPath
        .split(separator: "/")
        .map { gitHubEscapedPathComponent(String($0)) }
        .joined(separator: "/")
}

// MARK: - Reaction roll-ups

/// Reaction counters the issue and comment loaders saw, kept so the
/// (display-only) reaction view needs no request per comment.
nonisolated final class GitHubReactionRollupStore: Sendable {
    enum Target: Hashable, Sendable {
        case issue(projectID: Int, number: Int)
        case comment(id: Int)
    }

    private static let capacity = 5_000
    private let rollups =
        OSAllocatedUnfairLock<[Target: GitHubReactionRollup]>(
            initialState: [:]
        )

    func record(
        _ rollup: GitHubReactionRollup?,
        for target: Target
    ) {
        rollups.withLock { rollups in
            if rollups.count >= Self.capacity {
                rollups.removeAll()
            }
            rollups[target] = rollup
        }
    }

    func rollup(
        for target: Target
    ) -> GitHubReactionRollup? {
        rollups.withLock { $0[target] }
    }
}

// MARK: - Issue loader

nonisolated struct GitHubIssueLoaderAdapter<
    Transport: GitLabHTTPTransport
>:
    GitLabIssueLoading,
    Sendable
{
    static var pageSize: Int { 30 }
    /// How many all-pull-request pages are skipped in one call so the
    /// list never shows an empty page that still has a next link.
    static var maxSkippedPages: Int { 5 }

    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>
    private let reactions: GitHubReactionRollupStore

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>,
        reactions: GitHubReactionRollupStore
    ) {
        self.client = client
        self.resolver = resolver
        self.reactions = reactions
    }

    /// Cross-repository assigned/created issues over the search
    /// API: `assignee:@me` / `author:@me`, open only, like the
    /// GitLab scopes. The search payloads carry the repository as
    /// `owner/name` (no id), so a stable id derived from the path
    /// feeds the routes; the resolver keeps the reverse mapping so
    /// the detail screens resolve the repository back.
    @concurrent
    func loadIssuesPage(
        for mode: GitLabIssueListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabIssuePage
    {
        let qualifier = switch mode {
        case .assigned:
            "assignee:@me"
        case .created:
            "author:@me"
        }
        return try await loadSearchIssuesPage(
            query: "\(qualifier) is:open type:issue",
            after: nextPageURL
        )
    }

    @concurrent
    private func loadSearchIssuesPage(
        query: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabIssuePage
    {
        // Search pages are page-numbered, not Link-paginated: the
        // app only surfaces the first pages of the preview.
        guard nextPageURL == nil else {
            return GitLabIssuePage(
                issues: [],
                nextPageURL: nil
            )
        }

        let response = try await searchIssuesPayload(
            query: query,
            page: 1
        )
        return GitLabIssuePage(
            issues: response.items.map {
                GitLabIssue(
                    $0,
                    projectID: Self.searchRepositoryID(
                        path: $0.repositoryPath ?? ""
                    ),
                    repositoryPath: $0.repositoryPath ?? ""
                )
            },
            nextPageURL: nil
        )
    }

    @concurrent
    private func searchIssuesPayload(
        query: String,
        page: Int
    ) async throws(ProviderError)
        -> GitHubSearchWorkItemResponse
    {
        // Full items decode into `GitHubIssue` through the same wire
        // model the list adapters use; `GitHubSearchWorkItemResponse`
        // is its search-envelope re-export.
        let response: GitHubSearchWorkItemResponse
        do {
            response = try await client.send(
                GitHubRESTRequest<GitHubSearchWorkItemResponse>
                    .json(
                        path: "search/issues",
                        query: [
                            ("q", query),
                            (
                                "per_page",
                                String(Self.pageSize)
                            ),
                            ("page", String(page)),
                        ]
                    )
            )
        } catch {
            throw .github(error)
        }
        for item in response.items {
            if let path = item.repositoryPath {
                resolver.remember(
                    repositoryID: Self.searchRepositoryID(
                        path: path
                    ),
                    fullPath: path
                )
            }
        }
        return response
    }

    /// The resolver needs ids the search payload never replies with
    /// (it identifies repositories by `owner/name`), so a stable id
    /// derived from the path is registered per session; the reverse
    /// map lets screen routes find the path back.
    nonisolated static func searchRepositoryID(
        path: String
    ) -> Int {
        gitHubSearchRepositoryID(path: path)
    }

    @concurrent
    func loadProjectIssuesPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabIssue>
    {
        let fullPath = try await resolver.resolve(
            repositoryID: projectID
        )
        let query: [(key: String, value: String)] = [
            ("state", Self.gitHubState(for: state)),
            ("sort", "updated"),
            ("direction", "desc"),
            ("per_page", String(Self.pageSize)),
        ]

        var cursor = nextPageURL
        var skippedPages = 0
        while true {
            let page = try await client.loadListPage(
                GitHubIssue.self,
                path: gitHubRepositoryAPIPath(fullPath)
                    + "/issues",
                query: query,
                after: cursor
            )
            // `/issues` also lists pull requests.
            let issues = page.items
                .filter { !$0.isPullRequest }
                .map {
                    GitLabIssue(
                        $0,
                        projectID: projectID,
                        repositoryPath: fullPath
                    )
                }

            if
                !issues.isEmpty
                    || page.nextPageURL == nil
                    || skippedPages >= Self.maxSkippedPages
            {
                return ResourcePage(
                    items: issues,
                    nextPageURL: page.nextPageURL
                )
            }
            skippedPages += 1
            cursor = page.nextPageURL
        }
    }

    @concurrent
    func loadIssue(
        at route: GitLabIssueRoute
    ) async throws(ProviderError) -> GitLabIssue {
        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )

        let issue: GitHubIssue
        do {
            issue = try await client.send(
                GitHubRESTRequest<GitHubIssue>.json(
                    path: gitHubRepositoryAPIPath(fullPath)
                        + "/issues/\(route.issueIID)"
                )
            )
        } catch {
            throw .github(error)
        }

        // The issues endpoint also answers for pull requests; those
        // belong to the pull request screens, not here.
        guard !issue.isPullRequest else {
            throw GitHubUnavailableService.notFound()
        }

        reactions.record(
            issue.reactions,
            for: .issue(
                projectID: route.projectID,
                number: route.issueIID
            )
        )
        return GitLabIssue(
            issue,
            projectID: route.projectID,
            repositoryPath: fullPath
        )
    }

    private static func gitHubState(
        for state: GitLabProjectIssueState
    ) -> String {
        switch state {
        case .opened:
            "open"
        case .closed:
            "closed"
        }
    }
}

// MARK: - Comments (discussions)

nonisolated struct GitHubDiscussionLoaderAdapter<
    Transport: GitLabHTTPTransport
>:
    GitLabDiscussionLoading,
    Sendable
{
    static var pageSize: Int { 30 }
    /// Pull request conversations are fetched whole (issue comments,
    /// reviews, inline comments): this many pages of 100 per source.
    static var pullPageLimit: Int { 10 }

    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>
    private let reactions: GitHubReactionRollupStore

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>,
        reactions: GitHubReactionRollupStore
    ) {
        self.client = client
        self.resolver = resolver
        self.reactions = reactions
    }

    @concurrent
    func loadDiscussionsPage(
        for resource: GitLabDiscussionResource,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabDiscussion>
    {
        let route: GitLabIssueRoute
        switch resource {
        case let .issue(issueRoute):
            route = issueRoute
        case let .mergeRequest(mergeRequestRoute):
            return try await loadPullDiscussions(
                for: mergeRequestRoute,
                after: nextPageURL
            )
        }

        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )
        let page = try await client.loadListPage(
            GitHubIssueComment.self,
            path: gitHubRepositoryAPIPath(fullPath)
                + "/issues/\(route.issueIID)/comments",
            query: [("per_page", String(Self.pageSize))],
            after: nextPageURL
        )

        for comment in page.items {
            reactions.record(
                comment.reactions,
                for: .comment(id: comment.id)
            )
        }
        return ResourcePage(
            items: page.items.map {
                GitLabDiscussion($0, route: route)
            },
            nextPageURL: page.nextPageURL
        )
    }
}

extension GitHubDiscussionLoaderAdapter {
    /// One page holding the whole conversation of a pull request;
    /// the three sources are interleaved chronologically, which no
    /// single GitHub list can do page by page.
    @concurrent
    fileprivate func loadPullDiscussions(
        for route: GitLabMergeRequestRoute,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabDiscussion>
    {
        guard nextPageURL == nil else {
            return ResourcePage(items: [], nextPageURL: nil)
        }

        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )
        let repositoryPath = gitHubRepositoryAPIPath(fullPath)
        let number = route.mergeRequestIID

        async let pull = client.sendResult(
            GitHubPullRequest.self,
            path: repositoryPath + "/pulls/\(number)"
        )
        async let issueComments = client.loadAllPages(
            GitHubIssueComment.self,
            path: repositoryPath + "/issues/\(number)/comments",
            pageLimit: Self.pullPageLimit
        )
        async let reviews = client.loadAllPages(
            GitHubPullReview.self,
            path: repositoryPath + "/pulls/\(number)/reviews",
            pageLimit: Self.pullPageLimit
        )
        async let reviewComments = client.loadAllPages(
            GitHubPullReviewComment.self,
            path: repositoryPath + "/pulls/\(number)/comments",
            pageLimit: Self.pullPageLimit
        )
        let loadedPull = await pull
        let loadedIssueComments = await issueComments
        let loadedReviews = await reviews
        let loadedReviewComments = await reviewComments

        let issueCommentList = try loadedIssueComments.get()
        let reviewCommentList = try loadedReviewComments.get()
        for comment in issueCommentList {
            reactions.record(
                comment.reactions,
                for: .comment(id: comment.id)
            )
        }
        for comment in reviewCommentList {
            reactions.record(
                comment.reactions,
                for: .comment(id: comment.id)
            )
        }

        return ResourcePage(
            items: GitHubPullDiscussions.build(
                issueComments: issueCommentList,
                reviews: try loadedReviews.get(),
                reviewComments: reviewCommentList,
                pull: try loadedPull.get(),
                route: route
            ),
            nextPageURL: nil
        )
    }
}

// MARK: - Reactions (display only)

nonisolated struct GitHubReactionLoaderAdapter:
    GitLabEmojiReactionLoading,
    GitLabEmojiReactionMutating,
    Sendable
{
    /// GitHub reaction content -> the emoji name the reaction UI
    /// renders.
    static let emojiNames: [String: String] = [
        "+1": "thumbsup",
        "-1": "thumbsdown",
        "laugh": "smile",
        "hooray": "tada",
        "confused": "confused",
        "heart": "heart",
        "rocket": "rocket",
        "eyes": "eyes",
    ]

    let store: GitHubReactionRollupStore

    /// Counter-only awards: the roll-up has no users, so every award
    /// is attributed to a placeholder that matches no account (the
    /// view then never marks a reaction as the viewer's own).
    func loadReactionsPage(
        for awardable: GitLabEmojiAwardable,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabEmojiAward>
    {
        let target: GitHubReactionRollupStore.Target
        switch awardable {
        case let .resource(.issue(route)):
            target = .issue(
                projectID: route.projectID,
                number: route.issueIID
            )
        case let .note(id, _):
            target = .comment(id: id)
        case .resource(.mergeRequest):
            // The pull request payload has no reaction roll-up of its
            // own; only comments do.
            return ResourcePage(items: [], nextPageURL: nil)
        }

        guard let rollup = store.rollup(for: target) else {
            return ResourcePage(items: [], nextPageURL: nil)
        }

        var awards: [GitLabEmojiAward] = []
        for content in GitHubReactionRollup.contents {
            guard
                let count = rollup.counts[content],
                let name = Self.emojiNames[content]
            else {
                continue
            }
            for _ in 0..<count {
                awards.append(
                    GitLabEmojiAward(
                        id: awards.count + 1,
                        name: name,
                        user: .gitHubGhost,
                        createdAt: Date(timeIntervalSince1970: 0),
                        updatedAt: Date(timeIntervalSince1970: 0),
                        awardableID: 0,
                        awardableType: "GitHubReactionRollup"
                    )
                )
            }
        }
        return ResourcePage(items: awards, nextPageURL: nil)
    }

    func addReaction(
        named name: String,
        to awardable: GitLabEmojiAwardable
    ) async throws(ProviderError)
        -> GitLabEmojiAward
    {
        throw GitHubUnavailableService.notFound()
    }

    func removeReaction(
        awardID: Int,
        from awardable: GitLabEmojiAwardable
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }
}
