import Foundation

typealias ProjectsModel =
    GitLabPaginatedResourceModel<
        Project,
        Int
    >

extension GitLabPaginatedResourceModel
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
                    GitLabSessionClientError
                ) -> GitLabResourcePage<Project> in
                let page = try await loader.loadProjectsPage(
                    for: mode,
                    after: nextPageURL
                )
                return page
            },
            loadFirstPage: {
                (
                    refreshBehavior:
                        GitLabCacheRefreshBehavior,
                    onPage:
                        @escaping @Sendable (
                            GitLabResourcePageEvent<
                                Project
                            >
                        ) async -> Void
                ) async throws(
                    GitLabSessionClientError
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
