import Foundation

/// Issue comments over `…/issues/{n}/comments` and
/// `…/issues/comments/{id}`. GitHub comments are flat, so plain
/// resources are single-note "individual" discussions; pull requests
/// share the issue comment endpoints for conversation comments and use
/// the review comment API for line threaded replies and diff comments.
nonisolated struct GitHubIssueCommentAdapter<
    Transport: GitLabHTTPTransport
>:
    GitLabDiscussionMutating,
    Sendable
{
    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>
    ) {
        self.client = client
        self.resolver = resolver
    }

    @concurrent
    func createDiscussion(
        for resource: GitLabDiscussionResource,
        body: GitLabDiscussionCommentBody
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussion
    {
        switch resource {
        case let .issue(route):
            do {
                let repositoryPath = try await apiRepositoryPath(
                    projectID: route.projectID
                )
                let comment: GitHubIssueComment = try await client
                    .sendJSON(
                        .post,
                        path: repositoryPath
                            + "/issues/\(route.issueIID)/comments",
                        body: body
                    )
                return GitLabDiscussion(comment, route: route)
            } catch {
                throw .request(error)
            }
        case let .mergeRequest(route):
            do {
                // PR conversation comments share the issue comment API.
                let repositoryPath = try await apiRepositoryPath(
                    projectID: route.projectID
                )
                let comment: GitHubIssueComment = try await client
                    .sendJSON(
                        .post,
                        path: repositoryPath
                            + "/issues/\(route.mergeRequestIID)/comments",
                        body: body
                    )
                return GitLabDiscussion(comment, route: route)
            } catch {
                throw .request(error)
            }
        }
    }

    @concurrent
    func updateNote(
        _ noteID: Int,
        in discussionID: String,
        for resource: GitLabDiscussionResource,
        body: GitLabDiscussionCommentBody
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussionNote
    {
        // Notes of an inline review thread ("thread-{root}") live on
        // `…/pulls/comments/{id}`; every other note edits through the
        // shared issue endpoint.
        if Self.reviewThreadID(discussionID) != nil {
            guard case let .mergeRequest(route) = resource else {
                throw .request(GitHubUnavailableService.notFound())
            }
            do {
                let repositoryPath = try await apiRepositoryPath(
                    projectID: route.projectID
                )
                let comment: GitHubPullReviewComment = try await client
                    .sendJSON(
                        .patch,
                        path: repositoryPath
                            + "/pulls/comments/\(noteID)",
                        body: body
                    )
                return GitHubPullReviewCommentDiscussion.note(
                    comment,
                    route: route
                )
            } catch {
                throw .request(error)
            }
        }
        switch resource {
        case let .issue(route):
            do {
                let repositoryPath = try await apiRepositoryPath(
                    projectID: route.projectID
                )
                let comment: GitHubIssueComment = try await client
                    .sendJSON(
                        .patch,
                        path: repositoryPath
                            + "/issues/comments/\(noteID)",
                        body: body
                    )
                return GitLabDiscussionNote(comment, route: route)
            } catch {
                throw .request(error)
            }
        case let .mergeRequest(route):
            do {
                let repositoryPath = try await apiRepositoryPath(
                    projectID: route.projectID
                )
                let comment: GitHubIssueComment = try await client
                    .sendJSON(
                        .patch,
                        path: repositoryPath
                            + "/issues/comments/\(noteID)",
                        body: body
                    )
                return GitLabDiscussionNote(comment, route: route)
            } catch {
                throw .request(error)
            }
        }
    }

    @concurrent
    func deleteNote(
        _ noteID: Int,
        in discussionID: String,
        for resource: GitLabDiscussionResource
    ) async throws(GitLabDiscussionMutationError) {
        if Self.reviewThreadID(discussionID) != nil {
            guard case let .mergeRequest(route) = resource else {
                throw .request(GitHubUnavailableService.notFound())
            }
            do {
                let repositoryPath = try await apiRepositoryPath(
                    projectID: route.projectID
                )
                try await client.sendNoContent(
                    .delete,
                    path: repositoryPath
                        + "/pulls/comments/\(noteID)"
                )
            } catch {
                throw .request(error)
            }
            return
        }
        switch resource {
        case let .issue(route):
            do {
                let repositoryPath = try await apiRepositoryPath(
                    projectID: route.projectID
                )
                try await client.sendNoContent(
                    .delete,
                    path: repositoryPath
                        + "/issues/comments/\(noteID)"
                )
            } catch {
                throw .request(error)
            }
        case let .mergeRequest(route):
            do {
                let repositoryPath = try await apiRepositoryPath(
                    projectID: route.projectID
                )
                try await client.sendNoContent(
                    .delete,
                    path: repositoryPath
                        + "/issues/comments/\(noteID)"
                )
            } catch {
                throw .request(error)
            }
        }
    }

    /// A PR conversation note is an individual "comment-{id}"
    /// discussion; inline review threads are "thread-{root}". Only
    /// threads have replies, and their notes edit and delete through
    /// the review comment endpoints.
    private static func reviewThreadID(
        _ discussionID: String
    ) -> Int? {
        guard discussionID.hasPrefix("thread-") else {
            return nil
        }
        return Int(discussionID.dropFirst("thread-".count))
    }

    /// Replies land on the thread root through the review comment
    /// reply endpoint; PR conversation notes and GitLab-shaped issue
    /// threads have nowhere to reply to.
    @concurrent
    func reply(
        to discussionID: String,
        in resource: GitLabDiscussionResource,
        body: GitLabDiscussionCommentBody
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussionNote
    {
        guard
            let rootID = Self.reviewThreadID(discussionID),
            case let .mergeRequest(route) = resource
        else {
            throw .request(GitHubUnavailableService.notFound())
        }
        do {
            let repositoryPath = try await apiRepositoryPath(
                projectID: route.projectID
            )
            let comment: GitHubPullReviewComment = try await client
                .sendJSON(
                    .post,
                    path: repositoryPath
                        + "/pulls/\(route.mergeRequestIID)/comments/\(rootID)/replies",
                    body: body
                )
            return GitHubPullReviewCommentDiscussion.note(
                comment,
                route: route
            )
        } catch {
            throw .request(error)
        }
    }

    /// A line comment through the pull request review comment API.
    /// GitHub takes one line number plus a side: a deletion comment
    /// (`oldLine` only) goes `LEFT`, additions and context lines go
    /// `RIGHT` anchored on the new line.
    @concurrent
    func createDiffDiscussion(
        for route: GitLabMergeRequestRoute,
        body: GitLabDiscussionCommentBody,
        position: GitLabDiffLinePosition
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussion
    {
        guard
            let anchored = GitHubReviewCommentAnchoring(
                position
            )
        else {
            throw .request(GitHubUnavailableService.notFound())
        }
        do {
            let repositoryPath = try await apiRepositoryPath(
                projectID: route.projectID
            )
            let comment: GitHubPullReviewComment = try await client
                .sendJSON(
                    .post,
                    path: repositoryPath
                        + "/pulls/\(route.mergeRequestIID)/comments",
                    body: GitHubPullReviewCommentBody(
                        body: body.body,
                        commitID: position.version.headSHA,
                        path: anchored.path,
                        line: anchored.line,
                        side: anchored.side
                    )
                )
            return GitHubPullReviewCommentDiscussion.discussion(
                comment,
                route: route,
                // The write response carries no diff data; echo the
                // position the composer anchored on so the diff index
                // places the thread without a reload.
                position: GitLabDiscussionPosition(
                    baseSHA: position.version.baseSHA,
                    startSHA: position.version.startSHA,
                    headSHA: position.version.headSHA,
                    positionType: "text",
                    oldPath: anchored.path,
                    newPath: anchored.path,
                    oldLine: anchored.side == "LEFT"
                        ? anchored.line : nil,
                    newLine: anchored.side == "RIGHT"
                        ? anchored.line : nil
                )
            )
        } catch {
            throw .request(error)
        }
    }

    // Single-discussion reads and thread resolution stay off (REST
    // lists carry everything the UI shows).

    func loadMergeRequestDiscussion(
        at route: GitLabMergeRequestRoute,
        discussionID: String
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussion
    {
        throw .request(GitHubUnavailableService.notFound())
    }

    func setMergeRequestDiscussionResolution(
        at route: GitLabMergeRequestRoute,
        discussionID: String,
        resolved: Bool
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussion
    {
        throw .request(GitHubUnavailableService.notFound())
    }

    private func apiRepositoryPath(
        projectID: Int
    ) async throws(ProviderError) -> String {
        gitHubRepositoryAPIPath(
            try await resolver.resolve(repositoryID: projectID)
        )
    }
}
