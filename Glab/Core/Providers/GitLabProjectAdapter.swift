import Foundation

nonisolated extension Project {
    /// Maps the provider's wire DTO onto the neutral view type.
    init(_ project: GitLabProject) {
        self.init(
            id: project.id,
            name: project.name,
            nameWithNamespace:
                project.nameWithNamespace,
            pathWithNamespace:
                project.pathWithNamespace,
            webURL: project.webURL,
            readmeURL: project.readmeURL,
            avatarURL: project.avatarURL,
            starCount: project.starCount,
            lastActivityAt: project.lastActivityAt,
            defaultBranch: project.defaultBranch,
            visibility: project.visibility,
            namespace: project.namespace,
            issuesAccessLevel:
                project.issuesAccessLevel,
            mergeRequestsAccessLevel:
                project.mergeRequestsAccessLevel,
            projectDescription:
                project.projectDescription,
            openIssuesCount:
                project.openIssuesCount,
            forksCount: project.forksCount
        )
    }
}

nonisolated extension GitLabProject {
    /// Maps the neutral view type back onto the wire DTO so
    /// Live GitLab services keep working with their own shape.
    init(_ project: Project) {
        self.init(
            id: project.id,
            name: project.name,
            nameWithNamespace:
                project.nameWithNamespace,
            pathWithNamespace:
                project.pathWithNamespace,
            webURL: project.webURL,
            readmeURL: project.readmeURL,
            avatarURL: project.avatarURL,
            starCount: project.starCount,
            lastActivityAt: project.lastActivityAt,
            defaultBranch: project.defaultBranch,
            visibility: project.visibility,
            namespace: project.namespace,
            issuesAccessLevel:
                project.issuesAccessLevel,
            mergeRequestsAccessLevel:
                project.mergeRequestsAccessLevel,
            projectDescription:
                project.projectDescription,
            openIssuesCount:
                project.openIssuesCount,
            forksCount: project.forksCount
        )
    }
}

/// GitLab adapter exposing the Live project loader behind the
/// provider-neutral capabilities.
nonisolated struct GitLabProjectLoaderAdapter:
    ProjectLoading,
    ProjectResolving,
    Sendable
{
    private let loader: any GitLabProjectLoading
        & GitLabProjectResolving

    init(
        loader: any GitLabProjectLoading
            & GitLabProjectResolving
    ) {
        self.loader = loader
    }

    @concurrent
    func loadProject(
        pathWithNamespace: String
    ) async throws(GitLabSessionClientError)
        -> Project
    {
        Project(
            try await loader.loadProject(
                pathWithNamespace: pathWithNamespace
            )
        )
    }

    @concurrent
    func loadProject(
        pathWithNamespace: String,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<Project>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        try await loader.loadProject(
            pathWithNamespace: pathWithNamespace,
            refreshBehavior: refreshBehavior
        ) {
            await onResponse(
                GitLabAPIResponseEvent(
                    value: Project($0.value),
                    metadata: $0.metadata,
                    source: $0.source,
                    cacheStoredAt: $0.cacheStoredAt
                )
            )
        }
    }

    @concurrent
    func loadProjectsPage(
        for mode: GitLabProjectListMode,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<Project>
    {
        let page = try await loader.loadProjectsPage(
            for: mode,
            after: nextPageURL
        )
        return GitLabResourcePage(
            items: page.projects.map(Project.init),
            nextPageURL: page.nextPageURL
        )
    }

    @concurrent
    func loadProjectsFirstPage(
        for mode: GitLabProjectListMode,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<Project>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        try await loader.loadProjectsFirstPage(
            for: mode,
            refreshBehavior: refreshBehavior
        ) {
            await onPage(
                GitLabResourcePageEvent(
                    page: GitLabResourcePage<Project>(
                        items: $0.page.items
                            .map(Project.init),
                        nextPageURL:
                            $0.page.nextPageURL,
                        totalCount:
                            $0.page.totalCount
                    ),
                    source: $0.source,
                    cacheStoredAt:
                        $0.cacheStoredAt
                )
            )
        }
    }
}

/// GitLab adapter exposing the Live starring service behind the
/// provider-neutral capability.
nonisolated struct GitLabProjectStarringAdapter:
    ProjectStarringServing,
    Sendable
{
    private let service:
        any GitLabProjectStarringServing

    init(
        service: any GitLabProjectStarringServing
    ) {
        self.service = service
    }

    @concurrent
    func isStarred(
        _ project: Project
    ) async throws(GitLabSessionClientError) -> Bool {
        try await service.isStarred(
            GitLabProject(project)
        )
    }

    @concurrent
    func setStarred(
        _ isStarred: Bool,
        for project: Project
    ) async throws(GitLabSessionClientError)
        -> Project
    {
        Project(
            try await service.setStarred(
                isStarred,
                for: GitLabProject(project)
            )
        )
    }
}
