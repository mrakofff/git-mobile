import Foundation

/// Issue creation over `POST /repos/{owner}/{repo}/issues`. Assignees
/// are not sent: the composer only has GitLab member ids to offer, and
/// GitHub assigns by login. Due date, confidentiality, iteration and
/// status have no GitHub counterpart and are dropped.
nonisolated struct GitHubIssueCreationAdapter<
    Transport: GitLabHTTPTransport
>:
    GitLabIssueCreationServing,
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

    /// Restored drafts verify their repository through this call before
    /// the composer enables submission.
    @concurrent
    func loadProject(
        projectID: Int
    ) async throws(ProviderError) -> Project {
        let repository: GitHubRepository = try await client.getJSON(
            path: "repositories/\(projectID)"
        )
        resolver.remember(
            repositoryID: repository.id,
            fullPath: repository.fullName
        )
        return Project(repository)
    }

    @concurrent
    func createIssue(
        _ input: GitLabIssueCreationInput
    ) async throws(ProviderError) -> GitLabIssue {
        let fullPath = try await resolver.resolve(
            repositoryID: input.projectID
        )
        let issue: GitHubIssue = try await client.sendJSON(
            .post,
            path: gitHubRepositoryAPIPath(fullPath) + "/issues",
            body: GitHubIssueCreateBody(
                title: input.title,
                body: input.rawDescription,
                labels: input.labelNames,
                milestone: input.milestone?.iid
            )
        )
        return GitLabIssue(
            issue,
            projectID: input.projectID,
            repositoryPath: fullPath
        )
    }

    func invalidateAffectedReads(
        projectID: Int
    ) async {}

    // Project, label and member pickers are not served for GitHub yet.

    func loadProjectsPage(
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<Project>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadProjectsFirstPage(
        search: String?,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    Project
                >
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadLabelsPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectLabel
        >
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadLabelsFirstPage(
        projectID: Int,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabProjectLabel
                >
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadMembersPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectMember
        >
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMembersFirstPage(
        projectID: Int,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabProjectMember
                >
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }
}
