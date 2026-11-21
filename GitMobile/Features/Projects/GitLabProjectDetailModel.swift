typealias GitLabProjectDetailState =
    ResourceDetailState<Project>

typealias GitLabProjectDetailModel =
    ResourceDetailModel<
        Project,
        GitLabProjectRoute
    >

extension ResourceDetailModel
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
                        ProviderError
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
                        CacheRefreshBehavior,
                    onResponse:
                        @escaping @Sendable (
                            APIResponseEvent<
                                Project
                            >
                        ) async -> Void
                ) async throws(
                    ProviderError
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
