import Foundation

nonisolated protocol IssueLoading: Sendable {
    func loadIssuesPage(
        for mode: GitLabIssueListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> GitLabIssuePage

    func loadIssuesFirstPage(
        for mode: GitLabIssueListMode,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabIssue>
            ) async -> Void
    ) async throws(ProviderError)

    func loadProjectIssuesPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabIssue>

    func loadProjectIssuesFirstPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabIssue
                >
            ) async -> Void
    ) async throws(ProviderError)

    func loadIssue(
        at route: GitLabIssueRoute
    ) async throws(ProviderError) -> GitLabIssue

    func loadIssue(
        at route: GitLabIssueRoute,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabIssue>
            ) async -> Void
    ) async throws(ProviderError)
}

extension IssueLoading {
    func loadIssuesFirstPage(
        for mode: GitLabIssueListMode,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabIssue>
            ) async -> Void
    ) async throws(ProviderError) {
        let page = try await loadIssuesPage(
            for: mode,
            after: nil
        )
        await onPage(
            ResourcePageEvent(
                page: ResourcePage(
                    items: page.issues,
                    nextPageURL:
                        page.nextPageURL
                ),
                source: .network
            )
        )
    }

    func loadProjectIssuesPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabIssue>
    {
        throw .api(.invalidResponse)
    }

    func loadProjectIssuesFirstPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabIssue
                >
            ) async -> Void
    ) async throws(ProviderError) {
        let page = try await loadProjectIssuesPage(
            projectID: projectID,
            state: state,
            after: nil
        )
        await onPage(
            ResourcePageEvent(
                page: page,
                source: .network
            )
        )
    }

    func loadIssue(
        at route: GitLabIssueRoute,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabIssue>
            ) async -> Void
    ) async throws(ProviderError) {
        await onResponse(
            APIResponseEvent(
                value: try await loadIssue(at: route),
                metadata: ResponseMetadata(),
                source: .network
            )
        )
    }
}

nonisolated struct LiveGitLabIssueLoader:
    IssueLoading,
    Sendable
{
    private let client: any GitLabPaginatedSessionRequestSending

    init(client: any GitLabPaginatedSessionRequestSending) {
        self.client = client
    }

    @concurrent
    func loadIssuesPage(
        for mode: GitLabIssueListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> GitLabIssuePage {
        let request: GitLabAPIPageRequest<[GitLabIssue]> =
            if let nextPageURL {
                .next(nextPageURL)
            } else {
                .initial(
                    GitLabIssueEndpoints.issues(
                        for: mode
                    )
                )
            }
        let response = try await client.sendPage(request)

        return GitLabIssuePage(
            issues: response.value,
            nextPageURL: response.metadata.nextPageURL
        )
    }

    @concurrent
    func loadIssuesFirstPage(
        for mode: GitLabIssueListMode,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabIssue>
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadPage(
            .initial(
                GitLabIssueEndpoints.issues(
                    for: mode
                )
            ),
            cachePolicy: .workList,
            refreshBehavior: refreshBehavior
        ) {
            await onPage(
                ResourcePageEvent(
                    apiResponse: $0
                )
            )
        }
    }

    @concurrent
    func loadProjectIssuesPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabIssue>
    {
        let request:
            GitLabAPIPageRequest<
                [GitLabIssue]
            > =
                if let nextPageURL {
                    .next(nextPageURL)
                } else {
                    .initial(
                        GitLabIssueEndpoints
                            .projectIssues(
                                projectID:
                                    projectID,
                                state: state
                            )
                    )
                }
        let response =
            try await client.sendPage(request)

        return ResourcePage(
            items: response.value,
            nextPageURL:
                response.metadata.nextPageURL,
            totalCount:
                response.metadata.totalCount
        )
    }

    @concurrent
    func loadProjectIssuesFirstPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabIssue
                >
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadPage(
            .initial(
                GitLabIssueEndpoints
                    .projectIssues(
                        projectID: projectID,
                        state: state
                    )
            ),
            cachePolicy: .workList,
            refreshBehavior: refreshBehavior
        ) {
            await onPage(
                ResourcePageEvent(
                    apiResponse: $0
                )
            )
        }
    }

    @concurrent
    func loadIssue(
        at route: GitLabIssueRoute
    ) async throws(ProviderError) -> GitLabIssue {
        try await client.send(
            GitLabIssueEndpoints.issue(at: route)
        )
    }

    @concurrent
    func loadIssue(
        at route: GitLabIssueRoute,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabIssue>
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadResponse(
            GitLabIssueEndpoints.issue(at: route),
            cachePolicy: .workItemDetail,
            refreshBehavior: refreshBehavior,
            onResponse: onResponse
        )
    }
}
