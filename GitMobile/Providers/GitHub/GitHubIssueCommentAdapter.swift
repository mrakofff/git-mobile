import Foundation

/// Issue comments over `…/issues/{n}/comments` and
/// `…/issues/comments/{id}`. GitHub comments are flat, so there are no
/// replies and no thread resolution; pull request conversations stay on
/// their own adapters.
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
        guard case let .issue(route) = resource else {
            throw .request(GitHubUnavailableService.notFound())
        }
        do {
            let repositoryPath = try await apiRepositoryPath(
                projectID: route.projectID
            )
            let comment: GitHubIssueComment = try await client.sendJSON(
                .post,
                path: repositoryPath
                    + "/issues/\(route.issueIID)/comments",
                body: body
            )
            return GitLabDiscussion(comment, route: route)
        } catch {
            throw .request(error)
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
        guard case let .issue(route) = resource else {
            throw .request(GitHubUnavailableService.notFound())
        }
        do {
            let repositoryPath = try await apiRepositoryPath(
                projectID: route.projectID
            )
            let comment: GitHubIssueComment = try await client.sendJSON(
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

    @concurrent
    func deleteNote(
        _ noteID: Int,
        in discussionID: String,
        for resource: GitLabDiscussionResource
    ) async throws(GitLabDiscussionMutationError) {
        guard case let .issue(route) = resource else {
            throw .request(GitHubUnavailableService.notFound())
        }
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

    // Pull request conversations and reply threads are not served for
    // GitHub issues.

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

    func createDiffDiscussion(
        for route: GitLabMergeRequestRoute,
        body: GitLabDiscussionCommentBody,
        position: GitLabDiffLinePosition
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussion
    {
        throw .request(GitHubUnavailableService.notFound())
    }

    func reply(
        to discussionID: String,
        in resource: GitLabDiscussionResource,
        body: GitLabDiscussionCommentBody
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussionNote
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
