import Foundation

typealias CommitsModel =
    GitLabPaginatedResourceModel<
        Commit,
        String
    >

extension GitLabPaginatedResourceModel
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
                    GitLabSessionClientError
                ) -> GitLabResourcePage<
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
                return GitLabResourcePage(
                    items: page.items,
                    nextPageURL:
                        page.nextPageURL
                )
            },
            loadFirstPage: {
                (
                    refreshBehavior:
                        GitLabCacheRefreshBehavior,
                    onPage:
                        @escaping @Sendable (
                            GitLabResourcePageEvent<
                                Commit
                            >
                        ) async -> Void
                ) async throws(
                    GitLabSessionClientError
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
    GitLabResourceDetailModel<
        [GitLabDiffFile],
        CommitDiffRoute
    >

extension GitLabResourceDetailModel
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
                    GitLabSessionClientError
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
                        GitLabCacheRefreshBehavior,
                    onResponse:
                        @escaping @Sendable (
                            GitLabAPIResponseEvent<
                                [GitLabDiffFile]
                            >
                        ) async -> Void
                ) async throws(
                    GitLabSessionClientError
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
