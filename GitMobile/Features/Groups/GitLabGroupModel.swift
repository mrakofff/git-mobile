import Foundation
import Observation

typealias GitLabGroupDetailModel =
    ResourceDetailModel<GitLabGroup, GitLabGroupRoute>

typealias GitLabSubgroupsModel =
    PaginatedResourceModel<GitLabGroup, Int>

typealias GitLabGroupProjectsModel =
    PaginatedResourceModel<Project, Int>

/// State of the read-only group screen: the group itself plus its
/// subgroup and project lists, which load in parallel because the
/// Groups API accepts the full path as the id.
@MainActor
@Observable
final class GitLabGroupModel {
    let route: GitLabGroupRoute
    let detail: GitLabGroupDetailModel
    let subgroups: GitLabSubgroupsModel
    let projects: GitLabGroupProjectsModel

    init(
        route: GitLabGroupRoute,
        loader: any GitLabGroupLoading
    ) {
        self.route = route
        let path = route.fullPath

        detail = GitLabGroupDetailModel(
            route: route,
            loadResource: {
                (route: GitLabGroupRoute)
                    async throws(ProviderError)
                    -> GitLabGroup in
                try await loader.loadGroup(
                    path: route.fullPath
                )
            },
            loadResourceEvents: {
                (
                    route: GitLabGroupRoute,
                    refreshBehavior: CacheRefreshBehavior,
                    onResponse:
                        @escaping @Sendable (
                            APIResponseEvent<GitLabGroup>
                        ) async -> Void
                ) async throws(ProviderError) -> Void in
                try await loader.loadGroup(
                    path: route.fullPath,
                    refreshBehavior: refreshBehavior,
                    onResponse: onResponse
                )
            }
        )
        subgroups = GitLabSubgroupsModel(
            loadPage: {
                (nextPageURL: URL?)
                    async throws(ProviderError)
                    -> ResourcePage<GitLabGroup> in
                try await loader.loadSubgroupsPage(
                    path: path,
                    after: nextPageURL
                )
            },
            loadFirstPage: {
                (
                    refreshBehavior: CacheRefreshBehavior,
                    onPage:
                        @escaping @Sendable (
                            ResourcePageEvent<GitLabGroup>
                        ) async -> Void
                ) async throws(ProviderError) -> Void in
                try await loader.loadSubgroupsFirstPage(
                    path: path,
                    refreshBehavior: refreshBehavior,
                    onPage: onPage
                )
            },
            identity: { $0.id },
            searchValues: { [$0.name, $0.fullPath] }
        )
        projects = GitLabGroupProjectsModel(
            loadPage: {
                (nextPageURL: URL?)
                    async throws(ProviderError)
                    -> ResourcePage<Project> in
                try await loader.loadProjectsPage(
                    path: path,
                    after: nextPageURL
                )
            },
            loadFirstPage: {
                (
                    refreshBehavior: CacheRefreshBehavior,
                    onPage:
                        @escaping @Sendable (
                            ResourcePageEvent<Project>
                        ) async -> Void
                ) async throws(ProviderError) -> Void in
                try await loader.loadProjectsFirstPage(
                    path: path,
                    refreshBehavior: refreshBehavior,
                    onPage: onPage
                )
            },
            identity: { $0.id },
            searchValues: { [$0.name, $0.pathWithNamespace] }
        )
    }

    var group: GitLabGroup? {
        guard case let .loaded(group) = detail.state else {
            return nil
        }
        return group
    }

    var authenticationFailure: ProviderError? {
        detail.authenticationFailure
            ?? subgroups.authenticationFailure
            ?? projects.authenticationFailure
    }

    func loadIfNeeded() async {
        async let detailLoad: Void = detail.loadIfNeeded()
        async let subgroupsLoad: Void = subgroups.loadIfNeeded()
        async let projectsLoad: Void = projects.loadIfNeeded()
        _ = await (detailLoad, subgroupsLoad, projectsLoad)
    }

    func refresh() async {
        async let detailLoad: Void = detail.retry()
        async let subgroupsLoad: Void = subgroups.refresh()
        async let projectsLoad: Void = projects.refresh()
        _ = await (detailLoad, subgroupsLoad, projectsLoad)
    }
}
