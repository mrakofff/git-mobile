import Foundation

nonisolated protocol GitLabProjectResolving:
    Sendable
{
    func loadProject(
        pathWithNamespace: String
    ) async throws(ProviderError)
        -> GitLabProject

    func loadProject(
        pathWithNamespace: String,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabProject
                >
            ) async -> Void
    ) async throws(ProviderError)
}

extension GitLabProjectResolving {
    func loadProject(
        pathWithNamespace: String,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabProject
                >
            ) async -> Void
    ) async throws(ProviderError) {
        let project = try await loadProject(
            pathWithNamespace:
                pathWithNamespace
        )
        await onResponse(
            APIResponseEvent(
                value: project,
                metadata:
                    ResponseMetadata(),
                source: .network
            )
        )
    }
}

nonisolated protocol GitLabProjectLoading:
    Sendable
{
    func loadProjectsPage(
        for mode: GitLabProjectListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabProjectPage

    func loadProjectsFirstPage(
        for mode: GitLabProjectListMode,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabProject>
            ) async -> Void
    ) async throws(ProviderError)
}

extension GitLabProjectLoading {
    func loadProjectsFirstPage(
        for mode: GitLabProjectListMode,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabProject>
            ) async -> Void
    ) async throws(ProviderError) {
        let page = try await loadProjectsPage(
            for: mode,
            after: nil
        )
        await onPage(
            ResourcePageEvent(
                page: ResourcePage(
                    items: page.projects,
                    nextPageURL: page.nextPageURL
                ),
                source: .network
            )
        )
    }
}

nonisolated struct LiveGitLabProjectLoader:
    GitLabProjectLoading,
    GitLabProjectResolving,
    Sendable
{
    private let client:
        any GitLabPaginatedSessionRequestSending

    init(
        client: any GitLabPaginatedSessionRequestSending
    ) {
        self.client = client
    }

    @concurrent
    func loadProject(
        pathWithNamespace: String
    ) async throws(ProviderError)
        -> GitLabProject
    {
        try await client.send(
            GitLabProjectEndpoints.project(
                pathWithNamespace:
                    pathWithNamespace
            )
        )
    }

    @concurrent
    func loadProject(
        pathWithNamespace: String,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabProject
                >
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadResponse(
            GitLabProjectEndpoints.project(
                pathWithNamespace:
                    pathWithNamespace
            ),
            cachePolicy: .projects,
            refreshBehavior: refreshBehavior,
            onResponse: onResponse
        )
    }

    @concurrent
    func loadProjectsPage(
        for mode: GitLabProjectListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabProjectPage
    {
        let request: GitLabAPIPageRequest<[GitLabProject]> =
            if let nextPageURL {
                .next(nextPageURL)
            } else {
                .initial(
                    GitLabProjectEndpoints.projects(
                        for: mode
                    )
                )
            }
        let response = try await client.sendPage(request)

        return GitLabProjectPage(
            projects: response.value,
            nextPageURL: response.metadata.nextPageURL
        )
    }

    @concurrent
    func loadProjectsFirstPage(
        for mode: GitLabProjectListMode,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabProject>
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadPage(
            .initial(
                GitLabProjectEndpoints.projects(
                    for: mode
                )
            ),
            cachePolicy: .projects,
            refreshBehavior: refreshBehavior
        ) {
            await onPage(
                ResourcePageEvent(
                    apiResponse: $0
                )
            )
        }
    }
}
