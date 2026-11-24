import Foundation

// GitHub pull request writes: approvals and merging, behind the
// neutral approval/merge service seams the merge request UI speaks.
// https://docs.github.com/en/rest/pulls/reviews
// https://docs.github.com/en/rest/pulls/pulls

// MARK: - Reviews -> approval summary

/// Builds the neutral approval summary from the PR review list. Each
/// reviewer's latest submitted review (`APPROVED` / `CHANGES_REQUESTED` /
/// `DISMISSED`) is their standing verdict; plain comments and pending
/// reviews do not change it — matching `GitHubPullRequestInfo.Reviews`.
nonisolated enum GitHubPullReviewSummary {
    /// `approvalsRequired` stays `nil`: GitHub keeps the required
    /// approvals rule server side (branch protection, exposed only
    /// through `mergeable_state`), so the readiness card reports
    /// approvals as "not required" while the list still names who
    /// approved.
    static func approvals(
        reviews: [GitHubPullReview],
        currentUserID: Int
    ) -> GitLabMergeRequestApprovalSummary {
        var latestStateByUser: [Int: String] = [:]
        var latestApproval: [Int: GitLabMergeRequestApproval] = [:]
        for review in reviews {
            // The list endpoint is chronological; the last entry per
            // user wins.
            guard let user = review.user else {
                continue
            }
            switch review.state {
            case "APPROVED":
                latestStateByUser[user.id] = review.state
                latestApproval[user.id] =
                    GitLabMergeRequestApproval(
                        user: GitLabAPIUser(user),
                        approvedAt: review.submittedAt
                    )
            case "CHANGES_REQUESTED", "DISMISSED":
                latestStateByUser[user.id] = review.state
                latestApproval[user.id] = nil
            default:
                break
            }
        }

        return GitLabMergeRequestApprovalSummary(
            approved: nil,
            approvalsRequired: nil,
            approvalsLeft: nil,
            approvedBy: Array(latestApproval.values),
            userHasApproved:
                latestStateByUser[currentUserID] == "APPROVED",
            // Nothing in the REST payload gates who may review; an
            // impossible attempt fails with 403.
            userCanApprove: true,
            requirePasswordToApprove: nil,
            requireReauthenticationToApprove: nil
        )
    }

    /// The current user's latest review to act on with unapprove;
    /// `nil` when they have no standing APPROVED verdict.
    static func approvedReview(
        reviews: [GitHubPullReview],
        currentUserID: Int
    ) -> GitHubPullReview? {
        reviews.last {
            $0.state == "APPROVED" && $0.user?.id == currentUserID
        }
    }
}

// MARK: - Request bodies

/// `POST …/pulls/{n}/reviews` body.
nonisolated struct GitHubPullReviewCreateBody: Encodable, Sendable {
    /// `APPROVE`, `REQUEST_CHANGES` or `COMMENT`; omitted it creates
    /// a PENDING review instead of submitting one.
    let event: String
    let body: String?
    let commitID: String?

    private enum CodingKeys: String, CodingKey {
        case event
        case body
        case commitID = "commit_id"
    }
}

/// `PUT …/pulls/{n}/reviews/{id}/dismissals` body. Dismissing a
/// submitted review is the only REST way to retract an approval:
/// `DELETE …/pulls/{n}/reviews/{id}` deletes pending reviews only.
/// The dismissal lands in the PR timeline as "review dismissed".
nonisolated struct GitHubPullReviewDismissalBody:
    Encodable,
    Sendable
{
    let message: String
    let event: String

    init(message: String) {
        self.message = message
        event = "DISMISS"
    }

    private enum CodingKeys: String, CodingKey {
        case message
        case event
    }
}

/// `PUT …/pulls/{n}/merge` body.
nonisolated struct GitHubPullMergeBody: Encodable, Sendable {
    /// `merge`, `squash` or `rebase`.
    let mergeMethod: String
    /// Optimistic concurrency: merge only while this is the head.
    let sha: String?

    private enum CodingKeys: String, CodingKey {
        case mergeMethod = "merge_method"
        case sha
    }
}

/// `PUT …/pulls/{n}/merge` response; the merge result is echoed, the
/// merged pull request itself needs its own read.
nonisolated struct GitHubPullMergeResponse:
    Decodable,
    Sendable
{
    let merged: Bool
    let sha: String?
    let message: String?
}

/// A `GET …/pulls/{n}` answer that names a different pull request:
/// endpoint confusion, not a network failure.
nonisolated struct InvalidPullResponse: Error, Sendable {}

// MARK: - Review comment writes -> neutral discussions

/// The single line number and side a review comment anchors on,
/// derived from the GitLab-shaped diff position: deletions (`oldLine`
/// only) anchor LEFT, additions and context lines anchor RIGHT on the
/// new line.
nonisolated struct GitHubReviewCommentAnchoring:
    Equatable,
    Sendable
{
    let path: String
    let line: Int
    let side: String

    init?(_ position: GitLabDiffLinePosition) {
        if position.newLine != nil {
            path = position.newPath
            line = position.newLine!
            side = "RIGHT"
        } else if let oldLine = position.oldLine {
            path = position.oldPath
            line = oldLine
            side = "LEFT"
        } else {
            return nil
        }
    }
}

/// `POST …/pulls/{n}/comments` body.
nonisolated struct GitHubPullReviewCommentBody:
    Encodable,
    Sendable
{
    let body: String
    let commitID: String?
    let path: String
    let line: Int
    let side: String

    private enum CodingKeys: String, CodingKey {
        case body
        case commitID = "commit_id"
        case path
        case line
        case side
    }
}

nonisolated enum GitHubPullReviewCommentDiscussion {
    /// The single-note thread shape a fresh diff comment reads as.
    /// `position` comes from the composer: a fresh comment needs it to
    /// land on the diff line without a reload.
    static func discussion(
        _ comment: GitHubPullReviewComment,
        route: GitLabMergeRequestRoute,
        position: GitLabDiscussionPosition? = nil
    ) -> GitLabDiscussion {
        GitLabDiscussion(
            id: "thread-\(comment.inReplyToID ?? comment.id)",
            individualNote: false,
            notes: [
                GitLabDiscussionNote(
                    reviewComment: comment,
                    route: route,
                    position: position
                )
            ]
        )
    }

    /// The note shape a reply or edit returns.
    static func note(
        _ comment: GitHubPullReviewComment,
        route: GitLabMergeRequestRoute
    ) -> GitLabDiscussionNote {
        GitLabDiscussionNote(
            reviewComment: comment,
            route: route
        )
    }
}

nonisolated extension GitLabDiscussion {
    /// PR conversation comments reuse the flat issue comment shape —
    /// they share the issue endpoints — with the discussion id and
    /// noteable fields pointed at the merge request. The id mirrors
    /// the read shape (`comment-{id}`, see
    /// `GitHubPullRequestAdapters.Conversations`) so a fresh POST
    /// reconciles against the loaded list instead of duplicating it.
    init(
        _ comment: GitHubIssueComment,
        route: GitLabMergeRequestRoute
    ) {
        self.init(
            id: "comment-\(comment.id)",
            individualNote: true,
            notes: [GitLabDiscussionNote(comment, route: route)]
        )
    }
}

nonisolated extension GitLabDiscussionNote {
    /// Maps an issue-shaped conversation comment onto the merge
    /// request note shape the PR timeline reads.
    init(
        _ comment: GitHubIssueComment,
        route: GitLabMergeRequestRoute
    ) {
        self.init(
            id: comment.id,
            type: nil,
            body: GitHubMarkdownBody.normalized(comment.body) ?? "",
            author: comment.user.map(GitLabAPIUser.init)
                ?? .gitHubGhost,
            createdAt: comment.createdAt,
            updatedAt: comment.updatedAt,
            system: false,
            noteableID: route.mergeRequestIID,
            noteableType: "MergeRequest",
            projectID: route.projectID,
            noteableIID: route.mergeRequestIID,
            confidential: nil,
            internalNote: nil,
            resolvable: false,
            resolved: false,
            resolvedBy: nil,
            resolvedAt: nil,
            position: nil
        )
    }
}

nonisolated extension GitLabDiscussionNote {
    /// Maps a written review comment onto the thread note shape. A
    /// fresh diff comment carries the position it was written at so
    /// the diff index places it without a reload; replies and edits
    /// reconcile into the loaded thread and pass `nil`, since the
    /// write response carries no diff data.
    init(
        reviewComment comment: GitHubPullReviewComment,
        route: GitLabMergeRequestRoute,
        position: GitLabDiscussionPosition? = nil
    ) {
        self.init(
            id: comment.id,
            type: "DiffNote",
            body: GitHubMarkdownBody.normalized(comment.body) ?? "",
            author: comment.user.map(GitLabAPIUser.init)
                ?? .gitHubGhost,
            createdAt: comment.createdAt,
            updatedAt: comment.updatedAt,
            system: false,
            noteableID: route.mergeRequestIID,
            noteableType: "MergeRequest",
            projectID: route.projectID,
            noteableIID: route.mergeRequestIID,
            confidential: nil,
            internalNote: nil,
            resolvable: false,
            resolved: false,
            resolvedBy: nil,
            resolvedAt: nil,
            position: position
        )
    }
}

/// GitHub pull request approvals and merging over the reviews and
/// merge endpoints. GitHub has no per-MR approval rules in REST, so
/// only the review-list summary and the approve/unapprove/merge
/// actions are served; rule endpoints stay stubbed.
nonisolated struct GitHubPullRequestWriteService<
    Transport: GitLabHTTPTransport
>:
    GitLabMergeRequestApprovalServing,
    GitLabMergeRequestMergeServing,
    Sendable
{
    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>
    private let currentUserID: Int

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>,
        currentUserID: Int
    ) {
        self.client = client
        self.resolver = resolver
        self.currentUserID = currentUserID
    }

    // MARK: Approval reading

    /// The pull request itself: the screen reconciles against the
    /// real object before acting.
    @concurrent
    func loadLatestMergeRequest(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequest
    {
        let fullPath = try await resolvePath(route.projectID)
        let path = gitHubRepositoryAPIPath(fullPath)
            + "/pulls/\(route.mergeRequestIID)"
        do {
            let pull = try await client.send(
                GitHubRESTRequest<GitHubPullRequest>.json(path: path)
            )
            guard pull.number == route.mergeRequestIID else {
                throw InvalidPullResponse()
            }
            return GitLabMergeRequest(
                pull,
                projectID: route.projectID,
                repositoryPath: fullPath
            )
        } catch let error as GitHubRESTClientError {
            throw .github(error)
        } catch {
            throw .api(.invalidResponse)
        }
    }

    /// Approval summary built from the review list.
    @concurrent
    func loadApprovalSummary(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary
    {
        GitHubPullReviewSummary.approvals(
            reviews: try await loadReviews(route),
            currentUserID: currentUserID
        )
    }

    // MARK: Approval writing

    /// Submits an APPROVE review for the revision the user confirmed.
    @concurrent
    func approve(
        at route: GitLabMergeRequestRoute,
        sha: String
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary
    {
        let pullPath = try await pullPath(route)
        try await client.sendJSONBody(
            .post,
            path: pullPath + "/reviews",
            body: GitHubPullReviewCreateBody(
                event: "APPROVE",
                body: nil,
                commitID: sha
            )
        )
        return try await summaryAfterMutation(route, pullPath)
    }

    /// Retracts the current user's approval by dismissing their
    /// latest submitted APPROVED review — see
    /// `GitHubPullReviewDismissalBody` for why dismissal is the way.
    @concurrent
    func unapprove(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary
    {
        let pullPath = try await pullPath(route)
        let reviews = try await loadReviews(route, pullPath)
        guard
            let approvedReview = GitHubPullReviewSummary
                .approvedReview(
                    reviews: reviews,
                    currentUserID: currentUserID
                )
        else {
            // Nothing to retract; the caller's summary already says
            // not approved, so surface the conflict that stands for.
            throw ProviderError.api(.validation(statusCode: 409))
        }
        try await client.sendJSONBody(
            .put,
            path: pullPath
                + "/reviews/\(approvedReview.id)/dismissals",
            body: GitHubPullReviewDismissalBody(
                message: "Removed approval."
            )
        )
        return try await summaryAfterMutation(route, pullPath)
    }

    // MARK: Approval rules (stubbed)

    /// Approval rules are a GitLab concept; GitHub's REST payload
    /// answers with branch protection, not per-MR rules.
    func loadApprovalDetails(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalDetailsAvailability
    {
        .unavailable
    }

    func loadApprovalDetails(
        at route: GitLabMergeRequestRoute,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onResponse: @escaping @Sendable (
            GitLabAPIResponseEvent<
                GitLabMergeRequestApprovalDetailsAvailability
            >
        ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadApprovalRule(
        at route: GitLabMergeRequestRoute,
        ruleID: Int
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalRule
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMembersPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabProjectMember>
    {
        throw GitHubUnavailableService.notFound()
    }

    func updateApprovalRule(
        at route: GitLabMergeRequestRoute,
        ruleID: Int,
        replacement: GitLabMergeRequestApprovalRuleReplacement
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalRule
    {
        throw GitHubUnavailableService.notFound()
    }

    // MARK: Merge

    @concurrent
    func preflight(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestMergePreflight
    {
        let fullPath = try await resolvePath(route.projectID)
        let pull = try await loadPull(route, fullPath)
        let reviews = try await loadReviews(
            route,
            gitHubRepositoryAPIPath(fullPath)
                + "/pulls/\(route.mergeRequestIID)"
        )
        return GitLabMergeRequestMergePreflight(
            mergeRequest: GitLabMergeRequest(
                pull,
                projectID: route.projectID,
                repositoryPath: fullPath
            ),
            approvalSummary: GitHubPullReviewSummary.approvals(
                reviews: reviews,
                currentUserID: currentUserID
            )
        )
    }

    /// Merges with the repository's default method: GitHub's REST
    /// payload carries no user-selectable method on this endpoint's
    /// neutral seam, and `squash`/`rebase` would rewrite history the
    /// UI does not offer a choice for. The `sha` pins the confirmed
    /// head (optimistic concurrency); 409 answers a moved head and
    /// 405 a non-mergeable pull request, which map to `.validation`
    /// and land as reconcile-or-reject in the merge model.
    @concurrent
    func merge(
        at route: GitLabMergeRequestRoute,
        sha: String,
        action: GitLabMergeRequestMergeAction
    ) async throws(ProviderError)
        -> GitLabMergeRequest
    {
        guard action == .mergeNow else {
            // Auto-merge on GitHub is a separate async API the spike
            // does not serve; the merge model never proposes it.
            throw ProviderError.api(.validation(statusCode: 422))
        }
        let fullPath = try await resolvePath(route.projectID)
        let pullPath = gitHubRepositoryAPIPath(fullPath)
            + "/pulls/\(route.mergeRequestIID)"
        let _: GitHubPullMergeResponse = try await client.sendJSON(
            .put,
            path: pullPath + "/merge",
            body: GitHubPullMergeBody(
                mergeMethod: "merge",
                sha: sha
            )
        )
        // The merge response echoes `{merged, sha, message}`; the
        // neutral seam needs the merged pull request, so re-read it.
        let pull = try await loadPull(route, fullPath)
        return GitLabMergeRequest(
            pull,
            projectID: route.projectID,
            repositoryPath: fullPath
        )
    }

    // MARK: Plumbing

    private func resolvePath(
        _ projectID: Int
    ) async throws(ProviderError) -> String {
        try await resolver.resolve(repositoryID: projectID)
    }

    private func pullPath(
        _ route: GitLabMergeRequestRoute
    ) async throws(ProviderError) -> String {
        gitHubRepositoryAPIPath(
            try await resolvePath(route.projectID)
        ) + "/pulls/\(route.mergeRequestIID)"
    }

    private func loadPull(
        _ route: GitLabMergeRequestRoute,
        _ fullPath: String
    ) async throws(ProviderError) -> GitHubPullRequest {
        let path = gitHubRepositoryAPIPath(fullPath)
            + "/pulls/\(route.mergeRequestIID)"
        do {
            let pull = try await client.send(
                GitHubRESTRequest<GitHubPullRequest>.json(path: path)
            )
            guard pull.number == route.mergeRequestIID else {
                throw InvalidPullResponse()
            }
            return pull
        } catch let error as GitHubRESTClientError {
            throw .github(error)
        } catch {
            throw .api(.invalidResponse)
        }
    }

    private func loadReviews(
        _ route: GitLabMergeRequestRoute,
        _ basePullPath: String? = nil
    ) async throws(ProviderError) -> [GitHubPullReview] {
        let path: String
        if let basePullPath {
            path = basePullPath + "/reviews"
        } else {
            path = try await pullPath(route) + "/reviews"
        }
        do throws(GitHubRESTClientError) {
            return try await client.send(
                GitHubRESTRequest<[GitHubPullReview]>.json(
                    path: path,
                    query: [("per_page", "100")]
                )
            )
        } catch {
            throw .github(error)
        }
    }

    private func summaryAfterMutation(
        _ route: GitLabMergeRequestRoute,
        _ pullPath: String
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary
    {
        GitHubPullReviewSummary.approvals(
            reviews: try await loadReviews(route, pullPath),
            currentUserID: currentUserID
        )
    }
}
