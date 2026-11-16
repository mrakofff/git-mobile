import Foundation

/// GitLab adapters exposing the Live commit and repository loaders
/// behind the provider-neutral capabilities.

nonisolated struct GitLabCommitLoaderAdapter:
    CommitLoading,
    Sendable
{
    private let loader: any GitLabCommitLoading

    init(
        loader: any GitLabCommitLoading
    ) {
        self.loader = loader
    }

    @concurrent
    func loadCommitsPage(
        projectID: Int,
        refName: String?,
        path: String?,
        all: Bool,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<Commit>
    {
        let page = try await loader.loadCommitsPage(
            projectID: projectID,
            refName: refName,
            path: path,
            all: all,
            after: nextPageURL
        )
        return GitLabResourcePage(
            items: page.commits.map(Commit.init),
            nextPageURL: page.nextPageURL
        )
    }

    @concurrent
    func loadCommitsFirstPage(
        projectID: Int,
        refName: String?,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<
                    Commit
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        try await loader.loadCommitsFirstPage(
            projectID: projectID,
            refName: refName,
            refreshBehavior: refreshBehavior
        ) { event in
            await onPage(
                GitLabResourcePageEvent(
                    page: GitLabResourcePage<Commit>(
                        items: event.page.items
                            .map(Commit.init),
                        nextPageURL:
                            event.page.nextPageURL,
                        totalCount:
                            event.page.totalCount
                    ),
                    source: event.source,
                    cacheStoredAt:
                        event.cacheStoredAt
                )
            )
        }
    }

    @concurrent
    func loadCommitDiff(
        at route: CommitDiffRoute
    ) async throws(GitLabSessionClientError)
        -> [GitLabDiffFile]
    {
        try await loader.loadCommitDiff(
            at: route.wireRoute
        )
    }

    @concurrent
    func loadCommitDiff(
        at route: CommitDiffRoute,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<
                    [GitLabDiffFile]
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        try await loader.loadCommitDiff(
            at: route.wireRoute,
            refreshBehavior: refreshBehavior,
            onResponse: onResponse
        )
    }
}

nonisolated struct GitLabRepositoryLoaderAdapter:
    RepositoryLoading,
    Sendable
{
    private let loader:
        any GitLabRepositoryLoading

    init(
        loader: any GitLabRepositoryLoading
    ) {
        self.loader = loader
    }

    @concurrent
    func loadTreePage(
        projectID: Int,
        ref: String,
        path: String,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<RepositoryEntry>
    {
        let page = try await loader.loadTreePage(
            projectID: projectID,
            ref: ref,
            path: path,
            after: nextPageURL
        )
        return GitLabResourcePage(
            items: page.entries.map(
                RepositoryEntry.init
            ),
            nextPageURL: page.nextPageURL
        )
    }

    @concurrent
    func loadTreeFirstPage(
        projectID: Int,
        ref: String,
        path: String,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<
                    RepositoryEntry
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        try await loader.loadTreeFirstPage(
            projectID: projectID,
            ref: ref,
            path: path,
            refreshBehavior: refreshBehavior
        ) { event in
            await onPage(
                GitLabResourcePageEvent(
                    page: GitLabResourcePage<
                        RepositoryEntry
                    >(
                        items: event.page.items
                            .map(
                                RepositoryEntry.init
                            ),
                        nextPageURL:
                            event.page.nextPageURL,
                        totalCount:
                            event.page.totalCount
                    ),
                    source: event.source,
                    cacheStoredAt:
                        event.cacheStoredAt
                )
            )
        }
    }

    @concurrent
    func loadBranchesPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<RepositoryBranch>
    {
        let page = try await loader
            .loadBranchesPage(
                projectID: projectID,
                search: search,
                after: nextPageURL
            )
        return GitLabResourcePage(
            items: page.branches.map(
                RepositoryBranch.init
            ),
            nextPageURL: page.nextPageURL
        )
    }

    @concurrent
    func loadBranch(
        projectID: Int,
        name: String
    ) async throws(GitLabSessionClientError)
        -> RepositoryBranch
    {
        RepositoryBranch(
            try await loader.loadBranch(
                projectID: projectID,
                name: name
            )
        )
    }

    @concurrent
    func loadTagsPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<RepositoryTag>
    {
        let page = try await loader.loadTagsPage(
            projectID: projectID,
            after: nextPageURL
        )
        return GitLabResourcePage(
            items: page.tags.map(
                RepositoryTag.init
            ),
            nextPageURL: page.nextPageURL
        )
    }

    @concurrent
    func loadSearchPage(
        projectID: Int,
        ref: String,
        query: String,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<
            RepositorySearchResult
        >
    {
        let page = try await loader
            .loadSearchPage(
                projectID: projectID,
                ref: ref,
                query: query,
                after: nextPageURL
            )
        return GitLabResourcePage(
            items: page.results.map(
                RepositorySearchResult.init
            ),
            nextPageURL: page.nextPageURL
        )
    }

    @concurrent
    func loadBlame(
        projectID: Int,
        ref: String,
        path: String
    ) async throws(GitLabSessionClientError)
        -> [BlameRange]
    {
        let ranges = try await loader.loadBlame(
            projectID: projectID,
            ref: ref,
            path: path
        )
        return ranges.map(BlameRange.init)
    }

    @concurrent
    func loadSource(
        at route: RepositoryFileRoute
    ) async throws(GitLabRepositorySourceLoadError)
        -> GitLabSourceDocument
    {
        try await loader.loadSource(at: route.wireRoute)
    }

    @concurrent
    func deleteFile(
        projectID: Int,
        ref: String,
        path: String,
        commitMessage: String
    ) async throws(GitLabSessionClientError)
        -> RepositoryFileCommitResponse
    {
        RepositoryFileCommitResponse(
            try await loader.deleteFile(
                projectID: projectID,
                ref: ref,
                path: path,
                commitMessage: commitMessage
            )
        )
    }
}
