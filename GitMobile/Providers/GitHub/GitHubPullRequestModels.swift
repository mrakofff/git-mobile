import Foundation

// GitHub REST v3 pull request wire models (tolerant readers).
// https://docs.github.com/en/rest/pulls/pulls
// https://docs.github.com/en/rest/pulls/reviews
// https://docs.github.com/en/rest/pulls/comments
// https://docs.github.com/en/rest/checks/runs
// https://docs.github.com/en/rest/commits/statuses

private nonisolated extension KeyedDecodingContainer {
    /// Optional field that never fails the whole payload: a wrong
    /// type or malformed value becomes `nil`.
    func lossy<Value: Decodable>(
        _ type: Value.Type,
        forKey key: Key
    ) -> Value? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}

// MARK: - Pull request

/// `head` / `base` of a pull request.
nonisolated struct GitHubPullBranch:
    Decodable,
    Equatable,
    Sendable
{
    let ref: String
    let sha: String
    /// `owner:branch`; differs from `ref` for pull requests from forks.
    let label: String?
    /// `nil` when the head repository (a fork) was deleted.
    let repositoryID: Int?
    let repositoryFullName: String?

    private enum CodingKeys: String, CodingKey {
        case ref
        case sha
        case label
        case repo
    }

    private struct Repository: Decodable {
        let id: Int?
        let fullName: String?

        private enum CodingKeys: String, CodingKey {
            case id
            case fullName = "full_name"
        }
    }

    init(
        ref: String,
        sha: String,
        label: String? = nil,
        repositoryID: Int? = nil,
        repositoryFullName: String? = nil
    ) {
        self.ref = ref
        self.sha = sha
        self.label = label
        self.repositoryID = repositoryID
        self.repositoryFullName = repositoryFullName
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        ref = try container.decode(String.self, forKey: .ref)
        sha = try container.decode(String.self, forKey: .sha)
        label = container.lossy(String.self, forKey: .label)
        let repository = container.lossy(
            Repository.self,
            forKey: .repo
        )
        repositoryID = repository?.id
        repositoryFullName = repository?.fullName
    }
}

/// One item of `GET /repos/{owner}/{repo}/pulls` or
/// `GET /repos/{owner}/{repo}/pulls/{number}`. The list items lack
/// everything the detail adds (`merged`, `mergeable*`, counters).
nonisolated struct GitHubPullRequest:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let number: Int
    let title: String
    let body: String?
    /// `open` or `closed`; a merged pull request is `closed` with
    /// `merged_at` set.
    let state: String
    let isDraft: Bool
    let user: GitHubIssueUser?
    let labels: [GitHubIssueLabel]
    let assignees: [GitHubIssueUser]
    /// Individual users only: requested teams have no `GitLabAPIUser`.
    let requestedReviewers: [GitHubIssueUser]
    let createdAt: Date
    let updatedAt: Date
    let closedAt: Date?
    let mergedAt: Date?
    let htmlURL: URL?
    let head: GitHubPullBranch
    let base: GitHubPullBranch

    // Detail only.
    let merged: Bool?
    let mergedBy: GitHubIssueUser?
    let mergeable: Bool?
    /// `clean`, `dirty`, `unstable`, `blocked`, `behind`, `draft`,
    /// `has_hooks`, `unknown`; kept raw so a future value never fails
    /// the payload.
    let mergeableState: String?
    let comments: Int?
    let reviewComments: Int?
    let commits: Int?
    let additions: Int?
    let deletions: Int?
    let changedFiles: Int?

    var isMerged: Bool {
        merged ?? (mergedAt != nil)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case number
        case title
        case body
        case state
        case draft
        case user
        case labels
        case assignees
        case requestedReviewers = "requested_reviewers"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case closedAt = "closed_at"
        case mergedAt = "merged_at"
        case htmlURL = "html_url"
        case head
        case base
        case merged
        case mergedBy = "merged_by"
        case mergeable
        case mergeableState = "mergeable_state"
        case comments
        case reviewComments = "review_comments"
        case commits
        case additions
        case deletions
        case changedFiles = "changed_files"
    }

    init(
        id: Int,
        number: Int,
        title: String,
        body: String? = nil,
        state: String,
        isDraft: Bool = false,
        user: GitHubIssueUser? = nil,
        labels: [GitHubIssueLabel] = [],
        assignees: [GitHubIssueUser] = [],
        requestedReviewers: [GitHubIssueUser] = [],
        createdAt: Date,
        updatedAt: Date,
        closedAt: Date? = nil,
        mergedAt: Date? = nil,
        htmlURL: URL? = nil,
        head: GitHubPullBranch,
        base: GitHubPullBranch,
        merged: Bool? = nil,
        mergedBy: GitHubIssueUser? = nil,
        mergeable: Bool? = nil,
        mergeableState: String? = nil,
        comments: Int? = nil,
        reviewComments: Int? = nil,
        commits: Int? = nil,
        additions: Int? = nil,
        deletions: Int? = nil,
        changedFiles: Int? = nil
    ) {
        self.id = id
        self.number = number
        self.title = title
        self.body = body
        self.state = state
        self.isDraft = isDraft
        self.user = user
        self.labels = labels
        self.assignees = assignees
        self.requestedReviewers = requestedReviewers
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.closedAt = closedAt
        self.mergedAt = mergedAt
        self.htmlURL = htmlURL
        self.head = head
        self.base = base
        self.merged = merged
        self.mergedBy = mergedBy
        self.mergeable = mergeable
        self.mergeableState = mergeableState
        self.comments = comments
        self.reviewComments = reviewComments
        self.commits = commits
        self.additions = additions
        self.deletions = deletions
        self.changedFiles = changedFiles
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        number = try container.decode(Int.self, forKey: .number)
        title = try container.decode(String.self, forKey: .title)
        body = container.lossy(String.self, forKey: .body)
        state = try container.decode(String.self, forKey: .state)
        isDraft =
            container.lossy(Bool.self, forKey: .draft) ?? false
        user = container.lossy(
            GitHubIssueUser.self,
            forKey: .user
        )
        labels =
            container.lossy(
                [GitHubIssueLabel].self,
                forKey: .labels
            ) ?? []
        assignees =
            container.lossy(
                [GitHubIssueUser].self,
                forKey: .assignees
            ) ?? []
        requestedReviewers =
            container.lossy(
                [GitHubIssueUser].self,
                forKey: .requestedReviewers
            ) ?? []
        createdAt = try container.decode(
            Date.self,
            forKey: .createdAt
        )
        updatedAt = try container.decode(
            Date.self,
            forKey: .updatedAt
        )
        closedAt = container.lossy(Date.self, forKey: .closedAt)
        mergedAt = container.lossy(Date.self, forKey: .mergedAt)
        htmlURL = container.lossy(URL.self, forKey: .htmlURL)
        head = try container.decode(
            GitHubPullBranch.self,
            forKey: .head
        )
        base = try container.decode(
            GitHubPullBranch.self,
            forKey: .base
        )
        merged = container.lossy(Bool.self, forKey: .merged)
        mergedBy = container.lossy(
            GitHubIssueUser.self,
            forKey: .mergedBy
        )
        mergeable = container.lossy(Bool.self, forKey: .mergeable)
        mergeableState = container.lossy(
            String.self,
            forKey: .mergeableState
        )
        comments = container.lossy(Int.self, forKey: .comments)
        reviewComments = container.lossy(
            Int.self,
            forKey: .reviewComments
        )
        commits = container.lossy(Int.self, forKey: .commits)
        additions = container.lossy(Int.self, forKey: .additions)
        deletions = container.lossy(Int.self, forKey: .deletions)
        changedFiles = container.lossy(
            Int.self,
            forKey: .changedFiles
        )
    }
}

// MARK: - Reviews

/// One item of `GET /repos/{owner}/{repo}/pulls/{number}/reviews`.
nonisolated struct GitHubPullReview:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let user: GitHubIssueUser?
    let body: String
    /// `APPROVED`, `CHANGES_REQUESTED`, `COMMENTED`, `DISMISSED`,
    /// `PENDING`; kept raw.
    let state: String
    let submittedAt: Date?
    let htmlURL: URL?
    let commitID: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case user
        case body
        case state
        case submittedAt = "submitted_at"
        case htmlURL = "html_url"
        case commitID = "commit_id"
    }

    init(
        id: Int,
        user: GitHubIssueUser? = nil,
        body: String = "",
        state: String,
        submittedAt: Date? = nil,
        htmlURL: URL? = nil,
        commitID: String? = nil
    ) {
        self.id = id
        self.user = user
        self.body = body
        self.state = state
        self.submittedAt = submittedAt
        self.htmlURL = htmlURL
        self.commitID = commitID
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        user = container.lossy(
            GitHubIssueUser.self,
            forKey: .user
        )
        body = container.lossy(String.self, forKey: .body) ?? ""
        state = try container.decode(String.self, forKey: .state)
        submittedAt = container.lossy(
            Date.self,
            forKey: .submittedAt
        )
        htmlURL = container.lossy(URL.self, forKey: .htmlURL)
        commitID = container.lossy(String.self, forKey: .commitID)
    }
}

/// One item of `GET /repos/{owner}/{repo}/pulls/{number}/comments`:
/// an inline review comment anchored to a diff line.
nonisolated struct GitHubPullReviewComment:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let reviewID: Int?
    let diffHunk: String?
    let path: String
    let commitID: String?
    let originalCommitID: String?
    let user: GitHubIssueUser?
    let body: String
    let createdAt: Date
    let updatedAt: Date
    let htmlURL: URL?
    /// Root comment of the thread this one replies to.
    let inReplyToID: Int?
    /// Line in the current diff; `nil` when the comment is outdated.
    let line: Int?
    let originalLine: Int?
    /// `LEFT` (deleted side) or `RIGHT` (added/context side).
    let side: String?
    let reactions: GitHubReactionRollup?

    private enum CodingKeys: String, CodingKey {
        case id
        case reviewID = "pull_request_review_id"
        case diffHunk = "diff_hunk"
        case path
        case commitID = "commit_id"
        case originalCommitID = "original_commit_id"
        case user
        case body
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case htmlURL = "html_url"
        case inReplyToID = "in_reply_to_id"
        case line
        case originalLine = "original_line"
        case side
        case reactions
    }

    init(
        id: Int,
        reviewID: Int? = nil,
        diffHunk: String? = nil,
        path: String,
        commitID: String? = nil,
        originalCommitID: String? = nil,
        user: GitHubIssueUser? = nil,
        body: String = "",
        createdAt: Date,
        updatedAt: Date,
        htmlURL: URL? = nil,
        inReplyToID: Int? = nil,
        line: Int? = nil,
        originalLine: Int? = nil,
        side: String? = nil,
        reactions: GitHubReactionRollup? = nil
    ) {
        self.id = id
        self.reviewID = reviewID
        self.diffHunk = diffHunk
        self.path = path
        self.commitID = commitID
        self.originalCommitID = originalCommitID
        self.user = user
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.htmlURL = htmlURL
        self.inReplyToID = inReplyToID
        self.line = line
        self.originalLine = originalLine
        self.side = side
        self.reactions = reactions
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        reviewID = container.lossy(Int.self, forKey: .reviewID)
        diffHunk = container.lossy(String.self, forKey: .diffHunk)
        path = try container.decode(String.self, forKey: .path)
        commitID = container.lossy(String.self, forKey: .commitID)
        originalCommitID = container.lossy(
            String.self,
            forKey: .originalCommitID
        )
        user = container.lossy(
            GitHubIssueUser.self,
            forKey: .user
        )
        body = container.lossy(String.self, forKey: .body) ?? ""
        createdAt = try container.decode(
            Date.self,
            forKey: .createdAt
        )
        updatedAt = try container.decode(
            Date.self,
            forKey: .updatedAt
        )
        htmlURL = container.lossy(URL.self, forKey: .htmlURL)
        inReplyToID = container.lossy(
            Int.self,
            forKey: .inReplyToID
        )
        line = container.lossy(Int.self, forKey: .line)
        originalLine = container.lossy(
            Int.self,
            forKey: .originalLine
        )
        side = container.lossy(String.self, forKey: .side)
        reactions = container.lossy(
            GitHubReactionRollup.self,
            forKey: .reactions
        )
    }
}

// MARK: - Files

/// One item of `GET /repos/{owner}/{repo}/pulls/{number}/files`.
/// `patch` is absent for binary files and for diffs GitHub deems too
/// large.
nonisolated struct GitHubPullFile:
    Decodable,
    Equatable,
    Sendable
{
    let filename: String
    /// `added`, `removed`, `modified`, `renamed`, `copied`, `changed`,
    /// `unchanged`.
    let status: String
    let additions: Int
    let deletions: Int
    let changes: Int
    let patch: String?
    let previousFilename: String?

    private enum CodingKeys: String, CodingKey {
        case filename
        case status
        case additions
        case deletions
        case changes
        case patch
        case previousFilename = "previous_filename"
    }

    init(
        filename: String,
        status: String,
        additions: Int = 0,
        deletions: Int = 0,
        changes: Int = 0,
        patch: String? = nil,
        previousFilename: String? = nil
    ) {
        self.filename = filename
        self.status = status
        self.additions = additions
        self.deletions = deletions
        self.changes = changes
        self.patch = patch
        self.previousFilename = previousFilename
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        filename = try container.decode(
            String.self,
            forKey: .filename
        )
        status = container.lossy(String.self, forKey: .status)
            ?? "modified"
        additions =
            container.lossy(Int.self, forKey: .additions) ?? 0
        deletions =
            container.lossy(Int.self, forKey: .deletions) ?? 0
        changes = container.lossy(Int.self, forKey: .changes) ?? 0
        patch = container.lossy(String.self, forKey: .patch)
        previousFilename = container.lossy(
            String.self,
            forKey: .previousFilename
        )
    }
}

// MARK: - Checks

/// One run of `GET /repos/{owner}/{repo}/commits/{ref}/check-runs`.
nonisolated struct GitHubCheckRun:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let name: String
    /// `queued`, `in_progress`, `completed` (and `waiting`,
    /// `requested`, `pending` for workflow-backed runs).
    let status: String
    /// `success`, `failure`, `neutral`, `cancelled`, `skipped`,
    /// `timed_out`, `action_required`, `startup_failure`, `stale`;
    /// `nil` until completed.
    let conclusion: String?
    let htmlURL: URL?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case status
        case conclusion
        case htmlURL = "html_url"
    }

    init(
        id: Int,
        name: String,
        status: String,
        conclusion: String? = nil,
        htmlURL: URL? = nil
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.conclusion = conclusion
        self.htmlURL = htmlURL
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        status = container.lossy(String.self, forKey: .status)
            ?? "completed"
        conclusion = container.lossy(
            String.self,
            forKey: .conclusion
        )
        htmlURL = container.lossy(URL.self, forKey: .htmlURL)
    }
}

nonisolated struct GitHubCheckRunsResponse:
    Decodable,
    Equatable,
    Sendable
{
    let totalCount: Int
    let checkRuns: [GitHubCheckRun]

    private enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case checkRuns = "check_runs"
    }

    init(totalCount: Int, checkRuns: [GitHubCheckRun]) {
        self.totalCount = totalCount
        self.checkRuns = checkRuns
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        checkRuns =
            container.lossy(
                [GitHubCheckRun].self,
                forKey: .checkRuns
            ) ?? []
        totalCount =
            container.lossy(Int.self, forKey: .totalCount)
            ?? checkRuns.count
    }
}

/// `GET /repos/{owner}/{repo}/commits/{ref}/status`: the combined
/// state of legacy commit statuses (not check runs).
nonisolated struct GitHubCombinedStatus:
    Decodable,
    Equatable,
    Sendable
{
    nonisolated struct Entry:
        Decodable,
        Equatable,
        Sendable
    {
        /// `success`, `pending`, `failure`, `error`.
        let state: String
        let context: String
    }

    /// `success`, `pending`, `failure`, `error`; `pending` also when
    /// there are no statuses at all.
    let state: String
    let totalCount: Int
    let statuses: [Entry]

    private enum CodingKeys: String, CodingKey {
        case state
        case totalCount = "total_count"
        case statuses
    }

    init(
        state: String,
        totalCount: Int,
        statuses: [Entry]
    ) {
        self.state = state
        self.totalCount = totalCount
        self.statuses = statuses
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        state = container.lossy(String.self, forKey: .state)
            ?? "pending"
        statuses =
            container.lossy([Entry].self, forKey: .statuses) ?? []
        totalCount =
            container.lossy(Int.self, forKey: .totalCount)
            ?? statuses.count
    }
}
