import Foundation

nonisolated protocol GitLabCommitLoading:
    Sendable
{
    func loadCommitsPage(
        projectID: Int,
        refName: String?,
        path: String?,
        all: Bool,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabCommitPage

    func loadCommitsFirstPage(
        projectID: Int,
        refName: String?,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabCommit
                >
            ) async -> Void
    ) async throws(ProviderError)

    func loadCommitDiff(
        at route: GitLabCommitDiffRoute
    ) async throws(ProviderError)
        -> [GitLabDiffFile]

    func loadCommitDiff(
        at route: GitLabCommitDiffRoute,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    [GitLabDiffFile]
                >
            ) async -> Void
    ) async throws(ProviderError)
}

extension GitLabCommitLoading {
    func loadCommitsFirstPage(
        projectID: Int,
        refName: String?,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabCommit
                >
            ) async -> Void
    ) async throws(ProviderError) {
        let page = try await loadCommitsPage(
            projectID: projectID,
            refName: refName,
            path: nil,
            all: false,
            after: nil
        )
        await onPage(
            ResourcePageEvent(
                page: ResourcePage(
                    items: page.commits,
                    nextPageURL:
                        page.nextPageURL
                ),
                source: .network
            )
        )
    }

    func loadCommitDiff(
        at route: GitLabCommitDiffRoute,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    [GitLabDiffFile]
                >
            ) async -> Void
    ) async throws(ProviderError) {
        let files = try await loadCommitDiff(
            at: route
        )
        await onResponse(
            APIResponseEvent(
                value: files,
                metadata:
                    ResponseMetadata(),
                source: .network
            )
        )
    }
}

nonisolated struct LiveGitLabCommitLoader:
    GitLabCommitLoading,
    Sendable
{
    private let client:
        any GitLabPaginatedSessionRequestSending

    init(
        client:
            any GitLabPaginatedSessionRequestSending
    ) {
        self.client = client
    }

    @concurrent
    func loadCommitsPage(
        projectID: Int,
        refName: String?,
        path: String?,
        all: Bool,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabCommitPage
    {
        let request:
            GitLabAPIPageRequest<
                [GitLabCommit]
            > =
            if let nextPageURL {
                .next(nextPageURL)
            } else {
                .initial(
                    GitLabCommitEndpoints
                        .commits(
                            projectID:
                                projectID,
                            refName: refName,
                            path: path,
                            all: all
                        )
                )
            }
        let response = try await client
            .sendPage(request)

        return GitLabCommitPage(
            commits: response.value,
            nextPageURL:
                response.metadata.nextPageURL
        )
    }

    @concurrent
    func loadCommitsFirstPage(
        projectID: Int,
        refName: String?,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabCommit
                >
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadPage(
            .initial(
                GitLabCommitEndpoints
                    .commits(
                        projectID: projectID,
                        refName: refName
                    )
            ),
            cachePolicy: .commitHistory,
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
    func loadCommitDiff(
        at route: GitLabCommitDiffRoute
    ) async throws(ProviderError)
        -> [GitLabDiffFile]
    {
        try await client.send(
            GitLabCommitEndpoints.diff(
                projectID: route.projectID,
                commitSHA: route.commitSHA
            )
        )
    }

    @concurrent
    func loadCommitDiff(
        at route: GitLabCommitDiffRoute,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    [GitLabDiffFile]
                >
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadResponse(
            GitLabCommitEndpoints.diff(
                projectID: route.projectID,
                commitSHA: route.commitSHA
            ),
            cachePolicy: .commitDiff,
            refreshBehavior: refreshBehavior,
            onResponse: onResponse
        )
    }
}
