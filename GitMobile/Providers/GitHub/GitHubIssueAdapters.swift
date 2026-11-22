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

private nonisolated func gitHubRepositoryAPIPath(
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

    /// "My issues" across repositories is the Home dashboard (G5).
    func loadIssuesPage(
        for mode: GitLabIssueListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabIssuePage
    {
        throw GitHubUnavailableService.notFound()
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
        // Pull request discussions arrive with the PR phase (G4).
        guard case let .issue(route) = resource else {
            throw GitHubUnavailableService.notFound()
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
            throw GitHubUnavailableService.notFound()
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
