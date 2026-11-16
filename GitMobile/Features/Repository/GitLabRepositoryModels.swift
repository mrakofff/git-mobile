import Foundation
import Observation

typealias RepositoryDirectoryModel =
    GitLabPaginatedResourceModel<
        RepositoryEntry,
        String
    >

extension GitLabPaginatedResourceModel
where
    Item == RepositoryEntry,
    Identity == String
{
    convenience init(
        projectID: Int,
        ref: String,
        path: String,
        loader: any RepositoryBrowsing
    ) {
        self.init(
            loadPage: {
                (nextPageURL: URL?) async throws(
                    GitLabSessionClientError
                ) -> GitLabResourcePage<
                    RepositoryEntry
                > in
                let page = try await loader
                    .loadTreePage(
                        projectID: projectID,
                        ref: ref,
                        path: path,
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
                                RepositoryEntry
                            >
                        ) async -> Void
                ) async throws(
                    GitLabSessionClientError
                ) -> Void in
                try await loader
                    .loadTreeFirstPage(
                        projectID: projectID,
                        ref: ref,
                        path: path,
                        refreshBehavior:
                            refreshBehavior,
                        onPage: onPage
                    )
            },
            identity: \RepositoryEntry.id,
            searchValues: {
                [$0.name, $0.path]
            }
        )
    }

    var sortedRepositoryEntries:
        [RepositoryEntry]
    {
        displayedItems.sorted {
            if
                $0.sortPriority
                    != $1.sortPriority
            {
                return $0.sortPriority
                    < $1.sortPriority
            }
            return $0.name.localizedStandardCompare(
                $1.name
            ) == .orderedAscending
        }
    }
}

typealias RepositoryBranchesModel =
    GitLabPaginatedResourceModel<
        RepositoryBranch,
        String
    >

extension GitLabPaginatedResourceModel
where
    Item == RepositoryBranch,
    Identity == String
{
    convenience init(
        projectID: Int,
        defaultBranchName: String? = nil,
        search: String? = nil,
        loader: any RepositoryBrowsing
    ) {
        self.init(
            loadPage: {
                (nextPageURL: URL?) async throws(
                    GitLabSessionClientError
                ) -> GitLabResourcePage<
                    RepositoryBranch
                > in
                let page = try await loader
                    .loadBranchesPage(
                        projectID: projectID,
                        search: search,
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
                    _:
                        GitLabCacheRefreshBehavior,
                    onPage:
                        @escaping @Sendable (
                            GitLabResourcePageEvent<
                                RepositoryBranch
                            >
                        ) async -> Void
                ) async throws(
                    GitLabSessionClientError
                ) -> Void in
                let loadedPage = try await loader
                    .loadBranchesPage(
                        projectID: projectID,
                        search: search,
                        after: nil
                    )
                var branches = loadedPage.items
                if
                    !branches.contains(
                        where: \.isDefault
                    ),
                    let defaultBranch = await loader
                        .loadDefaultBranchIfAvailable(
                            projectID: projectID,
                            name: defaultBranchName
                        )
                {
                    branches.removeAll {
                        $0.name == defaultBranch.name
                    }
                    branches.insert(defaultBranch, at: 0)
                }
                await onPage(
                    GitLabResourcePageEvent(
                        page: GitLabResourcePage(
                            items: branches,
                            nextPageURL:
                                loadedPage.nextPageURL
                        ),
                        source: .network
                    )
                )
            },
            identity: \RepositoryBranch.name,
            searchValues: { [$0.name] }
        )
    }

    var sortedRepositoryBranches:
        [RepositoryBranch]
    {
        displayedItems.sorted {
            if $0.isDefault != $1.isDefault {
                return $0.isDefault
            }
            return $0.name.localizedStandardCompare(
                $1.name
            ) == .orderedAscending
        }
    }
}

private extension RepositoryBrowsing {
    func loadDefaultBranchIfAvailable(
        projectID: Int,
        name: String?
    ) async -> RepositoryBranch? {
        guard let name, !name.isEmpty else {
            return nil
        }
        return try? await loadBranch(
            projectID: projectID,
            name: name
        )
    }
}

@MainActor
@Observable
final class RepositorySearchModel {
    private(set) var results:
        [RepositorySearchResult] = []
    private(set) var nextPageURL: URL?
    private(set) var error:
        GitLabSessionClientError?
    private(set) var isSearching = false
    private(set) var isLoadingNextPage = false
    private(set) var didSearch = false

    private let projectID: Int
    private let ref: String
    private let loader:
        any RepositoryBrowsing
    private var currentQuery = ""

    init(
        projectID: Int,
        ref: String,
        loader: any RepositoryBrowsing
    ) {
        self.projectID = projectID
        self.ref = ref
        self.loader = loader
    }

    var authenticationFailure:
        GitLabSessionClientError?
    {
        guard
            error?.requiresReauthentication
                == true
        else {
            return nil
        }
        return error
    }

    func search(_ query: String) async {
        let query = query.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !query.isEmpty else {
            clear()
            return
        }

        currentQuery = query
        isSearching = true
        isLoadingNextPage = false
        error = nil
        nextPageURL = nil
        results = []
        didSearch = false

        do {
            let page = try await loader
                .loadSearchPage(
                    projectID: projectID,
                    ref: ref,
                    query: query,
                    after: nil
                )
            guard
                !Task.isCancelled,
                currentQuery == query
            else {
                return
            }
            results = Self.deduplicated(
                page.items
            )
            nextPageURL = page.nextPageURL
            didSearch = true
        } catch {
            guard
                !Task.isCancelled,
                currentQuery == query
            else {
                return
            }
            self.error = error
            didSearch = true
        }
        if currentQuery == query {
            isSearching = false
        }
    }

    func loadNextPageIfNeeded(
        after result:
            RepositorySearchResult
    ) async {
        guard
            results.last?.id == result.id,
            let nextPageURL,
            !isSearching,
            !isLoadingNextPage
        else {
            return
        }

        isLoadingNextPage = true
        error = nil
        let query = currentQuery
        do {
            let page = try await loader
                .loadSearchPage(
                    projectID: projectID,
                    ref: ref,
                    query: query,
                    after: nextPageURL
                )
            guard
                !Task.isCancelled,
                currentQuery == query
            else {
                return
            }
            results = Self.deduplicated(
                results + page.items
            )
            self.nextPageURL =
                page.nextPageURL
        } catch {
            guard
                !Task.isCancelled,
                currentQuery == query
            else {
                return
            }
            self.error = error
        }
        if currentQuery == query {
            isLoadingNextPage = false
        }
    }

    func retry() async {
        await search(currentQuery)
    }

    private func clear() {
        currentQuery = ""
        results = []
        nextPageURL = nil
        error = nil
        isSearching = false
        isLoadingNextPage = false
        didSearch = false
    }

    private static func deduplicated(
        _ results:
            [RepositorySearchResult]
    ) -> [RepositorySearchResult] {
        var seen: Set<String> = []
        return results.filter {
            seen.insert($0.id).inserted
        }
    }
}

@MainActor
@Observable
final class RepositoryFileModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded(GitLabSourceDocument)
        case failed(
            GitLabRepositorySourceLoadError
        )
    }

    private(set) var state: State = .idle

    private let route:
        RepositoryFileRoute
    private let loader:
        any RepositorySourceLoading

    init(
        route: RepositoryFileRoute,
        loader:
            any RepositorySourceLoading
    ) {
        self.route = route
        self.loader = loader
    }

    var authenticationFailure:
        GitLabSessionClientError?
    {
        guard
            case let .failed(error) = state
        else {
            return nil
        }
        return error.authenticationFailure
    }

    func loadIfNeeded() async {
        guard state == .idle else {
            return
        }
        await load()
    }

    func retry() async {
        await load()
    }

    private func load() async {
        state = .loading
        do {
            let document = try await loader
                .loadSource(at: route)
            guard !Task.isCancelled else {
                return
            }
            state = .loaded(document)
        } catch {
            guard !Task.isCancelled else {
                return
            }
            state = .failed(error)
        }
    }
}

typealias RepositoryTagsModel =
    GitLabPaginatedResourceModel<
        RepositoryTag,
        String
    >

extension GitLabPaginatedResourceModel
where
    Item == RepositoryTag,
    Identity == String
{
    convenience init(
        projectID: Int,
        loader: any RepositoryBrowsing
    ) {
        self.init(
            loadPage: {
                (nextPageURL: URL?) async throws(
                    GitLabSessionClientError
                ) -> GitLabResourcePage<
                    RepositoryTag
                > in
                let page = try await loader
                    .loadTagsPage(
                        projectID: projectID,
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
                    _:
                        GitLabCacheRefreshBehavior,
                    onPage:
                        @escaping @Sendable (
                            GitLabResourcePageEvent<
                                RepositoryTag
                            >
                        ) async -> Void
                ) async throws(
                    GitLabSessionClientError
                ) -> Void in
                let loadedPage = try await loader
                    .loadTagsPage(
                        projectID: projectID,
                        after: nil
                    )
                await onPage(
                    GitLabResourcePageEvent(
                        page: GitLabResourcePage(
                            items: loadedPage.items,
                            nextPageURL:
                                loadedPage
                                .nextPageURL
                        ),
                        source: .network
                    )
                )
            },
            identity: \RepositoryTag.name,
            searchValues: { [$0.name] }
        )
    }
}
