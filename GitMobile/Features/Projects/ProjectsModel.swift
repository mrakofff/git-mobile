import Foundation

typealias ProjectsModel =
    PaginatedResourceModel<
        Project,
        Int
    >

extension PaginatedResourceModel
where
    Item == Project,
    Identity == Int
{
    convenience init(
        mode: GitLabProjectListMode,
        loader: any ProjectLoading
    ) {
        self.init(
            loadPage: {
                (nextPageURL: URL?) async throws(
                    ProviderError
                ) -> ResourcePage<Project> in
                let page = try await loader.loadProjectsPage(
                    for: mode,
                    after: nextPageURL
                )
                return page
            },
            loadFirstPage: {
                (
                    refreshBehavior:
                        CacheRefreshBehavior,
                    onPage:
                        @escaping @Sendable (
                            ResourcePageEvent<
                                Project
                            >
                        ) async -> Void
                ) async throws(
                    ProviderError
                ) -> Void in
                try await loader.loadProjectsFirstPage(
                    for: mode,
                    refreshBehavior: refreshBehavior,
                    onPage: onPage
                )
            },
            identity: { $0.id },
            searchValues: {
                [
                    $0.name,
                    $0.nameWithNamespace,
                    $0.pathWithNamespace,
                    $0.visibility.title,
                    $0.namespace?.name,
                    $0.namespace?.path,
                    $0.namespace?.fullPath,
                ]
                .compactMap(\.self)
            }
        )
    }

    var projects: [Project] {
        items
    }

    var displayedProjects: [Project] {
        displayedItems
    }
}
