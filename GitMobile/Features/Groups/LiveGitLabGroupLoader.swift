import Foundation

/// Read-only Groups API capability behind the group screen. Lists are
/// addressed by the group's full path, so they load in parallel with
/// the group itself.
nonisolated protocol GitLabGroupLoading: Sendable {
    func loadGroup(
        path: String
    ) async throws(ProviderError) -> GitLabGroup

    func loadGroup(
        path: String,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabGroup>
            ) async -> Void
    ) async throws(ProviderError)

    func loadSubgroupsPage(
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabGroup>

    func loadSubgroupsFirstPage(
        path: String,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabGroup>
            ) async -> Void
    ) async throws(ProviderError)

    func loadProjectsPage(
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<Project>

    func loadProjectsFirstPage(
        path: String,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<Project>
            ) async -> Void
    ) async throws(ProviderError)
}

nonisolated struct LiveGitLabGroupLoader:
    GitLabGroupLoading,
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
    func loadGroup(
        path: String
    ) async throws(ProviderError) -> GitLabGroup {
        try await client.send(
            GitLabGroupEndpoints.group(path: path)
        )
    }

    @concurrent
    func loadGroup(
        path: String,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabGroup>
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadResponse(
            GitLabGroupEndpoints.group(path: path),
            cachePolicy: .projects,
            refreshBehavior: refreshBehavior,
            onResponse: onResponse
        )
    }

    @concurrent
    func loadSubgroupsPage(
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabGroup>
    {
        let request: GitLabAPIPageRequest<[GitLabGroup]> =
            if let nextPageURL {
                .next(nextPageURL)
            } else {
                .initial(
                    GitLabGroupEndpoints.subgroups(
                        path: path
                    )
                )
            }
        let response = try await client.sendPage(request)
        return ResourcePage(
            items: response.value,
            nextPageURL: response.metadata.nextPageURL
        )
    }

    @concurrent
    func loadSubgroupsFirstPage(
        path: String,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabGroup>
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadPage(
            .initial(
                GitLabGroupEndpoints.subgroups(path: path)
            ),
            cachePolicy: .projects,
            refreshBehavior: refreshBehavior
        ) {
            await onPage(
                ResourcePageEvent(apiResponse: $0)
            )
        }
    }

    @concurrent
    func loadProjectsPage(
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<Project>
    {
        let request: GitLabAPIPageRequest<[GitLabProject]> =
            if let nextPageURL {
                .next(nextPageURL)
            } else {
                .initial(
                    GitLabGroupEndpoints.projects(path: path)
                )
            }
        let response = try await client.sendPage(request)
        return ResourcePage(
            items: response.value.map(Project.init),
            nextPageURL: response.metadata.nextPageURL
        )
    }

    @concurrent
    func loadProjectsFirstPage(
        path: String,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<Project>
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadPage(
            .initial(
                GitLabGroupEndpoints.projects(path: path)
            ),
            cachePolicy: .projects,
            refreshBehavior: refreshBehavior
        ) {
            await onPage(
                ResourcePageEvent(
                    page: ResourcePage(
                        items: $0.value.map(Project.init),
                        nextPageURL: $0.metadata.nextPageURL,
                        totalCount: $0.metadata.totalCount
                    ),
                    source: $0.source,
                    cacheStoredAt: $0.cacheStoredAt
                )
            )
        }
    }
}
