import Foundation

/// Title and description edits of an issue over `PATCH …/issues/{n}`.
nonisolated struct GitHubIssueEditAdapter<
    Transport: GitLabHTTPTransport
>:
    GitLabResourceEditing,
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
    func loadLatest(
        _ target: GitLabResourceEditTarget
    ) async throws(ProviderError)
        -> GitLabResourceEditResult
    {
        let route = try issueRoute(for: target)
        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )
        let issue: GitHubIssue = try await client.getJSON(
            path: Self.issuePath(fullPath, route: route)
        )
        return try editResult(
            issue,
            route: route,
            fullPath: fullPath
        )
    }

    @concurrent
    func update(
        _ target: GitLabResourceEditTarget,
        changes: GitLabResourceEditChanges
    ) async throws(ProviderError)
        -> GitLabResourceEditResult
    {
        let route = try issueRoute(for: target)
        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )
        let issue: GitHubIssue = try await client.sendJSON(
            .patch,
            path: Self.issuePath(fullPath, route: route),
            body: GitHubIssueUpdateBody(
                title: changes.title,
                body: changes.description
            )
        )
        return try editResult(
            issue,
            route: route,
            fullPath: fullPath
        )
    }

    @concurrent
    func invalidateAffectedReads(
        for target: GitLabResourceEditTarget
    ) async {}

    private func issueRoute(
        for target: GitLabResourceEditTarget
    ) throws(ProviderError) -> GitLabIssueRoute {
        guard case let .issue(route) = target else {
            throw GitHubUnavailableService.notFound()
        }
        return route
    }

    private func editResult(
        _ issue: GitHubIssue,
        route: GitLabIssueRoute,
        fullPath: String
    ) throws(ProviderError) -> GitLabResourceEditResult {
        guard !issue.isPullRequest else {
            throw GitHubUnavailableService.notFound()
        }
        return .issue(
            GitLabIssue(
                issue,
                projectID: route.projectID,
                repositoryPath: fullPath
            )
        )
    }

    private static func issuePath(
        _ fullPath: String,
        route: GitLabIssueRoute
    ) -> String {
        gitHubRepositoryAPIPath(fullPath)
            + "/issues/\(route.issueIID)"
    }
}
