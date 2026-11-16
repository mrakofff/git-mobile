typealias GitLabProjectDetailState =
    GitLabResourceDetailState<Project>

typealias GitLabProjectDetailModel =
    GitLabResourceDetailModel<
        Project,
        GitLabProjectRoute
    >

extension GitLabResourceDetailModel
where
    Resource == Project,
    Route == GitLabProjectRoute
{
    convenience init(
        route: GitLabProjectRoute,
        loader: any ProjectResolving
    ) {
        self.init(
            route: route,
            initialResource:
                route.initialProject,
            loadResource: {
                (route: GitLabProjectRoute)
                    async throws(
                        GitLabSessionClientError
                    ) -> Project in
                try await loader.loadProject(
                    pathWithNamespace:
                        route.pathWithNamespace
                )
            },
            loadResourceEvents: {
                (
                    route: GitLabProjectRoute,
                    refreshBehavior:
                        GitLabCacheRefreshBehavior,
                    onResponse:
                        @escaping @Sendable (
                            GitLabAPIResponseEvent<
                                Project
                            >
                        ) async -> Void
                ) async throws(
                    GitLabSessionClientError
                ) -> Void in
                try await loader.loadProject(
                    pathWithNamespace:
                        route.pathWithNamespace,
                    refreshBehavior:
                        refreshBehavior,
                    onResponse: onResponse
                )
            }
        )
    }
}
