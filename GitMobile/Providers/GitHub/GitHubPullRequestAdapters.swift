import Foundation
import os

// GitHub pull requests (read) behind the existing merge request,
// discussion and diff seams. The merge request UI speaks
// `GitLabMergeRequest` / `GitLabDiscussion` / `GitLabDiffFile`; these
// adapters map GitHub payloads onto them instead of renaming the
// GitLab-named types. GitHub-only facts travel in
// `GitLabMergeRequest.gitHub`.

// MARK: - Pull request -> merge request

nonisolated extension GitHubPullRequestInfo {
    init(
        _ pull: GitHubPullRequest,
        checks: Checks? = nil,
        reviews: Reviews? = nil
    ) {
        let isFork =
            pull.head.repositoryFullName
            != pull.base.repositoryFullName
        self.init(
            mergeableState: MergeableState(
                rawValue: pull.mergeableState
            ),
            mergeable: pull.mergeable,
            mergedBy: pull.mergedBy.map(GitLabAPIUser.init),
            commentCount: pull.comments.flatMap { comments in
                pull.reviewComments.map { comments + $0 }
            },
            commitCount: pull.commits,
            forkHeadLabel: isFork ? pull.head.label : nil,
            checks: checks,
            reviews: reviews
        )
    }
}

nonisolated extension GitLabMergeRequest {
    /// `projectID` is the repository id and `repositoryPath` its
    /// `owner/name`: pull request payloads carry neither as plain
    /// fields.
    init(
        _ pull: GitHubPullRequest,
        projectID: Int,
        repositoryPath: String,
        checks: GitHubPullRequestInfo.Checks? = nil,
        reviews: GitHubPullRequestInfo.Reviews? = nil
    ) {
        let info = GitHubPullRequestInfo(
            pull,
            checks: checks,
            reviews: reviews
        )
        self.init(
            id: pull.id,
            iid: pull.number,
            projectID: projectID,
            title: pull.title,
            description: GitHubMarkdownBody.normalized(pull.body),
            state: Self.gitLabState(for: pull),
            draft: pull.isDraft,
            legacyWorkInProgress: nil,
            labels: pull.labels.map(\.name),
            author: pull.user.map(GitLabAPIUser.init)
                ?? .gitHubGhost,
            assignees: pull.assignees.map(GitLabAPIUser.init),
            reviewers: pull.state == "open"
                ? pull.requestedReviewers.map(GitLabAPIUser.init)
                : [],
            sourceBranch: info.forkHeadLabel ?? pull.head.ref,
            targetBranch: pull.base.ref,
            userNotesCount: info.commentCount ?? 0,
            createdAt: pull.createdAt,
            updatedAt: pull.updatedAt,
            closedAt: pull.closedAt,
            mergedAt: pull.mergedAt,
            webURL: pull.htmlURL,
            references: GitLabMergeRequestReferences(
                short: "#\(pull.number)",
                relative: "#\(pull.number)",
                full: "\(repositoryPath)#\(pull.number)"
            ),
            sha: pull.head.sha,
            // One diff version per head commit: GitHub has no
            // separate start commit, so `start` repeats the base.
            diffRefs: GitLabMergeRequestDiffRefs(
                baseSHA: pull.base.sha,
                startSHA: pull.base.sha,
                headSHA: pull.head.sha
            ),
            changesCount: pull.changedFiles.map(String.init),
            detailedMergeStatus: nil,
            hasConflicts: nil,
            blockingDiscussionsResolved: nil,
            headPipeline: nil,
            mergeWhenPipelineSucceeds: nil,
            userPermissions: nil,
            gitHub: info
        )
    }

    /// GitHub says `open` / `closed` and flags merges separately;
    /// the merge request UI keys on GitLab's `opened` / `closed` /
    /// `merged`. Unknown values pass through and render as unknown.
    private static func gitLabState(
        for pull: GitHubPullRequest
    ) -> String {
        if pull.isMerged {
            return "merged"
        }
        switch pull.state {
        case "open":
            return "opened"
        default:
            return pull.state
        }
    }
}

// MARK: - Files -> diff files

nonisolated extension GitLabDiffFile {
    /// A file without `patch` is binary, empty or too large for
    /// GitHub to render; the REST payload does not say which. Changed
    /// lines without a patch read as "too large", none as "no text".
    init(_ file: GitHubPullFile) {
        let isRenamed = file.status == "renamed"
        self.init(
            oldPath: file.previousFilename ?? file.filename,
            newPath: file.filename,
            diff: file.patch ?? "",
            isNewFile: file.status == "added",
            isRenamedFile: isRenamed,
            isDeletedFile: file.status == "removed",
            isTooLarge: file.patch == nil
                && file.additions + file.deletions > 0
        )
    }
}

// MARK: - Diff hunk geometry

/// Reads the position of a review comment out of its `diff_hunk`:
/// GitHub reports one line number plus a side, GitLab positions need
/// the old and new line of a context line.
nonisolated enum GitHubDiffHunk {
    enum LineKind: Equatable, Sendable {
        case context
        case addition
        case deletion
    }

    /// Kind of the last hunk line (the commented one) and the offset
    /// between its old and new line numbers (`old - new`).
    static func tail(
        _ hunk: String?
    ) -> (kind: LineKind, offset: Int)? {
        guard let hunk else {
            return nil
        }
        let lines = hunk.split(
            separator: "\n",
            omittingEmptySubsequences: false
        )
        guard
            let header = lines.first,
            var (old, new) = starts(in: String(header))
        else {
            return nil
        }

        var kind: LineKind?
        for line in lines.dropFirst() {
            switch line.first {
            case "+":
                new += 1
                kind = .addition
            case "-":
                old += 1
                kind = .deletion
            case "\\":
                continue
            default:
                old += 1
                new += 1
                kind = .context
            }
        }
        return kind.map { ($0, old - new) }
    }

    /// `@@ -12,7 +14,9 @@` -> (12, 14).
    private static func starts(
        in header: String
    ) -> (Int, Int)? {
        guard header.hasPrefix("@@") else {
            return nil
        }
        let numbers = header.split(separator: " ")
            .dropFirst()
            .prefix(2)
            .compactMap { part -> Int? in
                part.dropFirst()
                    .split(separator: ",")
                    .first
                    .flatMap { Int($0) }
            }
        guard numbers.count == 2 else {
            return nil
        }
        return (numbers[0], numbers[1])
    }
}

// MARK: - Discussions

nonisolated enum GitHubPullDiscussions {
    /// Builds the merge request discussion list:
    /// - issue comments (the PR conversation) become single-note
    ///   "individual" discussions, as in G3;
    /// - a review with a verdict or a body becomes one single-note
    ///   discussion (its inline comments are threads of their own);
    /// - inline review comments become diff discussions, one thread
    ///   per root comment (`in_reply_to_id`), positioned on the diff
    ///   of the current head.
    static func build(
        issueComments: [GitHubIssueComment],
        reviews: [GitHubPullReview],
        reviewComments: [GitHubPullReviewComment],
        pull: GitHubPullRequest,
        route: GitLabMergeRequestRoute
    ) -> [GitLabDiscussion] {
        var discussions: [GitLabDiscussion] = []

        for comment in issueComments {
            discussions.append(
                GitLabDiscussion(
                    id: "comment-\(comment.id)",
                    individualNote: true,
                    notes: [
                        note(
                            id: comment.id,
                            type: nil,
                            body: comment.body,
                            user: comment.user,
                            createdAt: comment.createdAt,
                            updatedAt: comment.updatedAt,
                            position: nil,
                            pull: pull,
                            route: route
                        )
                    ]
                )
            )
        }

        for review in reviews {
            guard
                review.state != "PENDING",
                let submittedAt = review.submittedAt
            else {
                continue
            }
            let verdict = Self.verdict(for: review.state)
            let body = review.body.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            guard verdict != nil || !body.isEmpty else {
                // A COMMENTED review only wrapping inline comments.
                continue
            }
            discussions.append(
                GitLabDiscussion(
                    id: "review-\(review.id)",
                    individualNote: true,
                    notes: [
                        note(
                            id: review.id,
                            type: nil,
                            body: [
                                verdict.map { "**\($0)**" },
                                body.isEmpty ? nil : body,
                            ]
                            .compactMap { $0 }
                            .joined(separator: "\n\n"),
                            user: review.user,
                            createdAt: submittedAt,
                            updatedAt: submittedAt,
                            position: nil,
                            pull: pull,
                            route: route
                        )
                    ]
                )
            )
        }

        discussions.append(
            contentsOf: threads(
                reviewComments,
                pull: pull,
                route: route
            )
        )

        return discussions.sorted {
            let lhs = $0.notes.first?.createdAt
                ?? .distantPast
            let rhs = $1.notes.first?.createdAt
                ?? .distantPast
            return lhs == rhs ? $0.id < $1.id : lhs < rhs
        }
    }

    private static func verdict(for state: String) -> String? {
        switch state {
        case "APPROVED":
            "Approved"
        case "CHANGES_REQUESTED":
            "Requested changes"
        case "DISMISSED":
            "Review dismissed"
        default:
            nil
        }
    }

    private static func threads(
        _ comments: [GitHubPullReviewComment],
        pull: GitHubPullRequest,
        route: GitLabMergeRequestRoute
    ) -> [GitLabDiscussion] {
        let byID = Dictionary(
            comments.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        /// Follows `in_reply_to_id` to the thread's first comment;
        /// a reply whose parent is missing starts its own thread.
        func rootID(of comment: GitHubPullReviewComment) -> Int {
            var current = comment
            var visited: Set<Int> = [current.id]
            while
                let parentID = current.inReplyToID,
                let parent = byID[parentID],
                visited.insert(parent.id).inserted
            {
                current = parent
            }
            return current.id
        }

        let grouped = Dictionary(
            grouping: comments,
            by: rootID(of:)
        )
        return grouped.compactMap { rootID, members in
            guard let root = byID[rootID] else {
                return nil
            }
            let position = position(of: root, pull: pull)
            let ordered = members.sorted {
                $0.createdAt == $1.createdAt
                    ? $0.id < $1.id
                    : $0.createdAt < $1.createdAt
            }
            return GitLabDiscussion(
                id: "thread-\(rootID)",
                individualNote: false,
                notes: ordered.map {
                    note(
                        id: $0.id,
                        type: "DiffNote",
                        body: $0.body,
                        user: $0.user,
                        createdAt: $0.createdAt,
                        updatedAt: $0.updatedAt,
                        position: position,
                        pull: pull,
                        route: route
                    )
                }
            )
        }
    }

    /// Diff position of a thread. A comment GitHub still maps to the
    /// current diff (`line` set) belongs to the head commit's diff
    /// version; an outdated one keeps the commit it was written on,
    /// so the diff screen lists it as outdated instead of pinning it
    /// to a line that moved.
    static func position(
        of root: GitHubPullReviewComment,
        pull: GitHubPullRequest
    ) -> GitLabDiscussionPosition {
        let isCurrent = root.line != nil
        let number = root.line ?? root.originalLine

        var oldLine: Int?
        var newLine: Int?
        if let number {
            if root.side?.uppercased() == "LEFT" {
                oldLine = number
            } else if
                let tail = GitHubDiffHunk.tail(root.diffHunk),
                tail.kind == .context
            {
                oldLine = number + tail.offset
                newLine = number
            } else {
                newLine = number
            }
        }

        return GitLabDiscussionPosition(
            baseSHA: pull.base.sha,
            startSHA: pull.base.sha,
            headSHA: isCurrent
                ? pull.head.sha
                : root.originalCommitID
                    ?? root.commitID
                    ?? pull.head.sha,
            positionType: "text",
            oldPath: root.path,
            newPath: root.path,
            oldLine: oldLine,
            newLine: newLine
        )
    }

    private static func note(
        id: Int,
        type: String?,
        body: String,
        user: GitHubIssueUser?,
        createdAt: Date,
        updatedAt: Date,
        position: GitLabDiscussionPosition?,
        pull: GitHubPullRequest,
        route: GitLabMergeRequestRoute
    ) -> GitLabDiscussionNote {
        GitLabDiscussionNote(
            id: id,
            type: type,
            body: GitHubMarkdownBody.normalized(body) ?? "",
            author: user.map(GitLabAPIUser.init) ?? .gitHubGhost,
            createdAt: createdAt,
            updatedAt: updatedAt,
            system: false,
            noteableID: pull.id,
            noteableType: "MergeRequest",
            projectID: route.projectID,
            noteableIID: route.mergeRequestIID,
            confidential: nil,
            internalNote: nil,
            // The REST API has no thread resolution (GraphQL only).
            resolvable: false,
            resolved: false,
            resolvedBy: nil,
            resolvedAt: nil,
            position: position
        )
    }
}

// MARK: - Request helpers

extension GitHubRESTClient {
    /// Follows `Link: rel="next"` up to `pageLimit` pages of 100.
    @concurrent
    func loadAllPages<Item: Decodable & Sendable>(
        _ itemType: Item.Type,
        path: String,
        pageLimit: Int
    ) async -> Result<[Item], ProviderError> {
        var items: [Item] = []
        var cursor: URL?
        do throws(ProviderError) {
            for _ in 0..<pageLimit {
                let page = try await loadListPage(
                    itemType,
                    path: path,
                    query: [("per_page", "100")],
                    after: cursor
                )
                items.append(contentsOf: page.items)
                guard let next = page.nextPageURL else {
                    break
                }
                cursor = next
            }
        } catch {
            return .failure(error)
        }
        return .success(items)
    }

    @concurrent
    func sendResult<Response: Decodable & Sendable>(
        _ responseType: Response.Type,
        path: String,
        query: [(key: String, value: String)] = []
    ) async -> Result<Response, ProviderError> {
        do {
            return .success(
                try await send(
                    GitHubRESTRequest<Response>.json(
                        path: path,
                        query: query
                    )
                )
            )
        } catch {
            return .failure(.github(error))
        }
    }
}

// MARK: - Diff summary store

/// Remembers the change counters of the pull requests the loader saw:
/// the diff summary seam asks by merge request id, which on GitHub
/// does not identify a repository.
nonisolated final class GitHubPullSummaryStore: Sendable {
    private static let capacity = 500
    private let summaries =
        OSAllocatedUnfairLock<[Int: GitLabMergeRequestDiffSummary]>(
            initialState: [:]
        )

    func record(_ pull: GitHubPullRequest) {
        guard
            let additions = pull.additions,
            let deletions = pull.deletions,
            let files = pull.changedFiles
        else {
            return
        }
        summaries.withLock { summaries in
            if summaries.count >= Self.capacity {
                summaries.removeAll()
            }
            summaries[pull.id] = GitLabMergeRequestDiffSummary(
                additions: additions,
                deletions: deletions,
                changes: additions + deletions,
                fileCount: files
            )
        }
    }

    func summary(
        forPullID id: Int
    ) -> GitLabMergeRequestDiffSummary? {
        summaries.withLock { $0[id] }
    }
}

// MARK: - Merge request loader

nonisolated struct GitHubMergeRequestLoaderAdapter<
    Transport: GitLabHTTPTransport
>:
    GitLabMergeRequestLoading,
    GitLabMergeRequestApprovalLoading,
    GitLabMergeRequestDiffLoading,
    GitLabMergeRequestDiffSummaryLoading,
    Sendable
{
    static var pageSize: Int { 30 }
    /// The merged/closed split filters client side, so those lists
    /// fetch bigger pages and skip pages that filter to nothing.
    static var filteredPageSize: Int { 50 }
    static var maxSkippedPages: Int { 5 }
    static var reviewPageLimit: Int { 5 }

    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>
    private let summaries: GitHubPullSummaryStore

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>,
        summaries: GitHubPullSummaryStore = GitHubPullSummaryStore()
    ) {
        self.client = client
        self.resolver = resolver
        self.summaries = summaries
    }

    /// Assigned / created / review-requested pull requests across
    /// repositories are the Home and Inbox work (G5). The search API
    /// answers them newest first; `Link` carries the next page.
    @concurrent
    func loadMergeRequestsPage(
        for mode: GitLabMergeRequestListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabMergeRequestPage
    {
        let relativePath =
            try GitHubPagination.validatedRelativePath(
                nextPageURL,
                apiBaseURL: client.apiBaseURL
            )
        let (path, query): (
            String,
            [(key: String, value: String)]
        ) =
            if let relativePath {
                (relativePath, [])
            } else {
                ("search/issues", Self.searchQuery(for: mode))
            }

        let search = try await client.sendSearch(
            envelope: GitHubSearchEnvelope<GitHubIssue>.self,
            path: path,
            query: query
        )
        return GitLabMergeRequestPage(
            mergeRequests: search.page.items.map {
                mergeRequest(from: $0)
            },
            nextPageURL: search.nextPageURL
        )
    }

    private static func searchQuery(
        for mode: GitLabMergeRequestListMode
    ) -> [(key: String, value: String)] {
        let qualifier =
            switch mode {
            case .assigned:
                "assignee:@me"
            case .created:
                "author:@me"
            case .reviewRequested:
                "review-requested:@me"
            }
        return [
            ("q", "\(qualifier) is:open type:pr"),
            ("sort", "updated"),
            ("order", "desc"),
            ("per_page", String(pageSize)),
        ]
    }

    /// Search items carry no branches, diff refs or pipeline; the
    /// detail screen loads those with the pull request itself. The
    /// repository path is remembered so that screen can resolve the
    /// id back to `owner/name`.
    private func mergeRequest(
        from issue: GitHubIssue
    ) -> GitLabMergeRequest {
        let repositoryPath = issue.repositoryPath ?? ""
        let projectID = gitHubSearchRepositoryID(
            path: repositoryPath
        )
        resolver.remember(
            repositoryID: projectID,
            fullPath: repositoryPath
        )
        return GitLabMergeRequest(
            id: issue.id,
            iid: issue.number,
            projectID: projectID,
            title: issue.title,
            description: GitHubMarkdownBody.normalized(issue.body),
            state: issue.state == "open" ? "opened" : issue.state,
            draft: issue.isDraft,
            legacyWorkInProgress: nil,
            labels: issue.labels.map(\.name),
            author: issue.user.map(GitLabAPIUser.init)
                ?? .gitHubGhost,
            assignees: issue.assignees.map(GitLabAPIUser.init),
            reviewers: [],
            sourceBranch: "",
            targetBranch: "",
            userNotesCount: issue.comments,
            createdAt: issue.createdAt,
            updatedAt: issue.updatedAt,
            closedAt: issue.closedAt,
            mergedAt: nil,
            webURL: issue.htmlURL,
            references: GitLabMergeRequestReferences(
                short: "#\(issue.number)",
                relative: "#\(issue.number)",
                full: "\(repositoryPath)#\(issue.number)"
            ),
            sha: nil,
            diffRefs: nil,
            changesCount: nil,
            detailedMergeStatus: nil,
            hasConflicts: nil,
            blockingDiscussionsResolved: nil,
            headPipeline: nil,
            mergeWhenPipelineSucceeds: nil,
            userPermissions: nil
        )
    }

    // MARK: List

    @concurrent
    func loadProjectMergeRequestsPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabMergeRequest>
    {
        let fullPath = try await resolver.resolve(
            repositoryID: projectID
        )
        // The merged and closed lists both come from `state=closed`
        // and are told apart by `merged_at`.
        let filtersClientSide = state != .opened
        let query: [(key: String, value: String)] = [
            ("state", state == .opened ? "open" : "closed"),
            ("sort", "updated"),
            ("direction", "desc"),
            (
                "per_page",
                String(
                    filtersClientSide
                        ? Self.filteredPageSize
                        : Self.pageSize
                )
            ),
        ]

        var cursor = nextPageURL
        var skippedPages = 0
        while true {
            let page = try await client.loadListPage(
                GitHubPullRequest.self,
                path: gitHubRepositoryAPIPath(fullPath) + "/pulls",
                query: query,
                after: cursor
            )
            let pulls = page.items.filter {
                switch state {
                case .opened:
                    true
                case .merged:
                    $0.isMerged
                case .closed:
                    !$0.isMerged
                }
            }

            if
                !pulls.isEmpty
                    || page.nextPageURL == nil
                    || skippedPages >= Self.maxSkippedPages
            {
                return ResourcePage(
                    items: pulls.map {
                        GitLabMergeRequest(
                            $0,
                            projectID: projectID,
                            repositoryPath: fullPath
                        )
                    },
                    nextPageURL: page.nextPageURL
                )
            }
            skippedPages += 1
            cursor = page.nextPageURL
        }
    }

    // MARK: Detail

    /// The pull request plus, tolerating their failure, its reviews
    /// and the checks on the head commit.
    @concurrent
    func loadMergeRequest(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError) -> GitLabMergeRequest {
        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )
        let repositoryPath = gitHubRepositoryAPIPath(fullPath)

        let pull = try await client.sendResult(
            GitHubPullRequest.self,
            path: repositoryPath
                + "/pulls/\(route.mergeRequestIID)"
        ).get()
        guard pull.number == route.mergeRequestIID else {
            throw .api(.invalidResponse)
        }

        async let reviews = client.loadAllPages(
            GitHubPullReview.self,
            path: repositoryPath
                + "/pulls/\(route.mergeRequestIID)/reviews",
            pageLimit: Self.reviewPageLimit
        )
        async let checkRuns = client.sendResult(
            GitHubCheckRunsResponse.self,
            path: repositoryPath
                + "/commits/\(pull.head.sha)/check-runs",
            query: [("per_page", "100")]
        )
        async let status = client.sendResult(
            GitHubCombinedStatus.self,
            path: repositoryPath
                + "/commits/\(pull.head.sha)/status"
        )
        let (reviewList, checkRunList, combinedStatus) =
            await (reviews, checkRuns, status)

        let checks: GitHubPullRequestInfo.Checks? =
            (try? checkRunList.get()).map {
                GitHubPullRequestInfo.Checks(
                    checkRuns: $0.checkRuns,
                    status: try? combinedStatus.get()
                )
            }
        let reviewSummary: GitHubPullRequestInfo.Reviews? =
            (try? reviewList.get()).map {
                GitHubPullRequestInfo.Reviews(
                    reviews: $0,
                    // A finished pull request is not waiting for
                    // anyone, whatever GitHub left in the list.
                    requestedReviewers: pull.state == "open"
                        ? pull.requestedReviewers
                        : []
                )
            }

        summaries.record(pull)
        return GitLabMergeRequest(
            pull,
            projectID: route.projectID,
            repositoryPath: fullPath,
            checks: checks,
            reviews: reviewSummary
        )
    }

    // MARK: Approvals

    /// GitHub has no approval counter; reviews are part of the
    /// merge request's `gitHub` facts instead.
    func loadMergeRequestApproval(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalAvailability
    {
        .unavailable
    }

    // MARK: Diff

    @concurrent
    func loadMergeRequestDiffsPage(
        at route: GitLabMergeRequestRoute,
        headSHA: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabMergeRequestDiffPage
    {
        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )
        let page = try await client.loadListPage(
            GitHubPullFile.self,
            path: gitHubRepositoryAPIPath(fullPath)
                + "/pulls/\(route.mergeRequestIID)/files",
            query: [("per_page", "100")],
            after: nextPageURL
        )
        return GitLabMergeRequestDiffPage(
            files: page.items.map(GitLabDiffFile.init),
            nextPageURL: page.nextPageURL,
            totalCount: nil
        )
    }

    func loadMergeRequestDiffSummary(
        mergeRequestID: Int
    ) async throws(ProviderError)
        -> GitLabMergeRequestDiffSummaryAvailability
    {
        summaries.summary(forPullID: mergeRequestID)
            .map { .available($0) } ?? .unavailable
    }
}
