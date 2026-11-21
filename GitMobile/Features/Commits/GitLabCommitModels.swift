import Foundation

typealias CommitsModel =
    PaginatedResourceModel<
        Commit,
        String
    >

extension PaginatedResourceModel
where
    Item == Commit,
    Identity == String
{
    convenience init(
        projectID: Int,
        refName: String?,
        loader: any CommitLoading
    ) {
        self.init(
            loadPage: {
                (nextPageURL: URL?) async throws(
                    ProviderError
                ) -> ResourcePage<
                    Commit
                > in
                let page =
                    try await loader
                    .loadCommitsPage(
                        projectID:
                            projectID,
                        refName: refName,
                        path: nil,
                        all: false,
                        after: nextPageURL
                    )
                return ResourcePage(
                    items: page.items,
                    nextPageURL:
                        page.nextPageURL
                )
            },
            loadFirstPage: {
                (
                    refreshBehavior:
                        CacheRefreshBehavior,
                    onPage:
                        @escaping @Sendable (
                            ResourcePageEvent<
                                Commit
                            >
                        ) async -> Void
                ) async throws(
                    ProviderError
                ) -> Void in
                try await loader
                    .loadCommitsFirstPage(
                        projectID:
                            projectID,
                        refName: refName,
                        refreshBehavior:
                            refreshBehavior,
                        onPage: onPage
                    )
            },
            firstPageRefreshMode:
                .retainLoadedTail,
            identity: \.id,
            searchValues: {
                [
                    $0.title,
                    $0.message,
                    $0.authorName,
                    $0.shortID,
                ]
            }
        )
    }

    var commits: [Commit] {
        items
    }

    var displayedCommits: [Commit] {
        displayedItems
    }
}

typealias CommitDiffModel =
    ResourceDetailModel<
        [GitLabDiffFile],
        CommitDiffRoute
    >

extension ResourceDetailModel
where
    Resource == [GitLabDiffFile],
    Route == CommitDiffRoute
{
    convenience init(
        route: CommitDiffRoute,
        loader: any CommitLoading
    ) {
        self.init(
            route: route,
            loadResource: {
                (
                    route:
                        CommitDiffRoute
                ) async throws(
                    ProviderError
                ) -> [GitLabDiffFile] in
                try await loader.loadCommitDiff(
                    at: route
                )
            },
            loadResourceEvents: {
                (
                    route:
                        CommitDiffRoute,
                    refreshBehavior:
                        CacheRefreshBehavior,
                    onResponse:
                        @escaping @Sendable (
                            APIResponseEvent<
                                [GitLabDiffFile]
                            >
                        ) async -> Void
                ) async throws(
                    ProviderError
                ) -> Void in
                try await loader
                    .loadCommitDiff(
                        at: route,
                        refreshBehavior:
                            refreshBehavior,
                        onResponse:
                            onResponse
                    )
            }
        )
    }
}
