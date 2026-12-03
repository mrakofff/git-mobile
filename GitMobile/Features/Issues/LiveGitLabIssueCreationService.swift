import Foundation

nonisolated protocol IssueCreationServing:
    Sendable
{
    func loadProject(
        projectID: Int
    ) async throws(ProviderError)
        -> Project

    func loadProjectsPage(
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<Project>

    func loadProjectsFirstPage(
        search: String?,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    Project
                >
            ) async -> Void
    ) async throws(ProviderError)

    func loadLabelsPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectLabel
        >

    func loadLabelsFirstPage(
        projectID: Int,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabProjectLabel
                >
            ) async -> Void
    ) async throws(ProviderError)

    func loadMembersPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectMember
        >

    func loadMembersFirstPage(
        projectID: Int,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabProjectMember
                >
            ) async -> Void
    ) async throws(ProviderError)

    func loadMilestones(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabIssueMilestone]

    func loadIterations(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabIssueIteration]

    func loadStatuses(
        projectPath: String
    ) async throws(ProviderError)
        -> [GitLabIssueWorkItemStatus]

    func createIssue(
        _ input: GitLabIssueCreationInput
    ) async throws(ProviderError)
        -> GitLabIssue

    func invalidateAffectedReads(
        projectID: Int
    ) async
}

extension IssueCreationServing {
    func loadMilestones(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabIssueMilestone]
    {
        []
    }

    func loadIterations(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabIssueIteration]
    {
        []
    }

    func loadStatuses(
        projectPath: String
    ) async throws(ProviderError)
        -> [GitLabIssueWorkItemStatus]
    {
        []
    }
}

nonisolated struct LiveGitLabIssueCreationService:
    IssueCreationServing,
    Sendable
{
    private let client:
        any GitLabPaginatedSessionRequestSending

    init(
        client:
            any GitLabPaginatedSessionRequestSending
    ) {
        self.client = client
    }

    @concurrent
    func loadProject(
        projectID: Int
    ) async throws(ProviderError)
        -> Project
    {
        Project(
            try await client.send(
                GitLabProjectEndpoints.project(
                    pathWithNamespace:
                        String(projectID)
                )
            )
        )
    }

    @concurrent
    func loadProjectsPage(
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<Project>
    {
        let page = try await loadPage(
            initial:
                GitLabProjectEndpoints
                .issueCreationProjects(
                    search: search
                ),
            after: nextPageURL
        )
        return ResourcePage(
            items: page.items.map(Project.init),
            nextPageURL: page.nextPageURL,
            totalCount: page.totalCount
        )
    }

    @concurrent
    func loadProjectsFirstPage(
        search: String?,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    Project
                >
            ) async -> Void
    ) async throws(ProviderError) {
        try await loadFirstPage(
            GitLabProjectEndpoints
                .issueCreationProjects(
                    search: search
                ),
            refreshBehavior:
                refreshBehavior
        ) {
            await onPage(
                ResourcePageEvent(
                    page: ResourcePage<Project>(
                        items: $0.page.items.map(
                            Project.init
                        ),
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

    @concurrent
    func loadLabelsPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectLabel
        >
    {
        try await loadPage(
            initial:
                GitLabIssueCreationEndpoints
                .labels(projectID: projectID),
            after: nextPageURL
        )
    }

    @concurrent
    func loadLabelsFirstPage(
        projectID: Int,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabProjectLabel
                >
            ) async -> Void
    ) async throws(ProviderError) {
        try await loadFirstPage(
            GitLabIssueCreationEndpoints
                .labels(projectID: projectID),
            refreshBehavior:
                refreshBehavior,
            onPage: onPage
        )
    }

    @concurrent
    func loadMembersPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectMember
        >
    {
        try await loadPage(
            initial:
                GitLabProjectMemberEndpoints
                .members(projectID: projectID),
            after: nextPageURL
        )
    }

    @concurrent
    func loadMembersFirstPage(
        projectID: Int,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabProjectMember
                >
            ) async -> Void
    ) async throws(ProviderError) {
        try await loadFirstPage(
            GitLabProjectMemberEndpoints
                .members(projectID: projectID),
            refreshBehavior:
                refreshBehavior,
            onPage: onPage
        )
    }

    @concurrent
    func loadMilestones(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabIssueMilestone]
    {
        try await client.send(
            GitLabIssueCreationEndpoints
                .milestones(
                    projectID: projectID
                )
        )
    }

    @concurrent
    func loadIterations(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabIssueIteration]
    {
        do {
            return try await client.send(
                GitLabIssueCreationEndpoints
                    .iterations(
                        projectID: projectID
                    )
            )
        } catch
            .api(.forbidden),
            .api(.notFound)
        {
            return []
        }
    }

    @concurrent
    func loadStatuses(
        projectPath: String
    ) async throws(ProviderError)
        -> [GitLabIssueWorkItemStatus]
    {
        let endpoint:
            GitLabAPIRequest<
                GitLabIssueCreationStatusGraphQLResponse
            >
        do {
            endpoint =
                try GitLabIssueCreationEndpoints
                    .statuses(
                        projectPath:
                            projectPath
                    )
        } catch {
            throw .api(.invalidResponse)
        }
        let response =
            try await client.send(endpoint)
        return response.validatedStatuses(
            projectPath: projectPath
        )
            ?? []
    }

    @concurrent
    func createIssue(
        _ input: GitLabIssueCreationInput
    ) async throws(ProviderError)
        -> GitLabIssue
    {
        do {
            if
                input.status != nil
                    || input.iteration != nil
            {
                let endpoint:
                    GitLabAPIRequest<
                        GitLabIssueCreateGraphQLResponse
                    >
                do {
                    endpoint =
                        try GitLabIssueEndpoints
                            .createWithWorkItemFields(
                                input
                            )
                } catch {
                    throw ProviderError
                        .api(.invalidResponse)
                }
                let response =
                    try await client.send(
                        endpoint
                    )
                guard
                    let route =
                        response
                        .validatedRoute(
                            projectID:
                                input.projectID
                        )
                else {
                    throw ProviderError
                        .api(.invalidResponse)
                }
                return try await client.send(
                    GitLabIssueEndpoints
                        .issue(at: route)
                )
            }

            let endpoint:
                GitLabAPIRequest<GitLabIssue>
            do {
                endpoint =
                    try GitLabIssueEndpoints
                        .create(input)
            } catch {
                throw ProviderError
                    .api(.invalidResponse)
            }
            return try await client.send(endpoint)
        } catch {
            let sessionError =
                error
                    as? ProviderError
                ?? .api(.transport)
            if
                sessionError
                    .mutationDeliveryCertainty
                    == .deliveryUnknown
            {
                await invalidateAffectedReads(
                    projectID:
                        input.projectID
                )
            }
            throw sessionError
        }
    }

    @concurrent
    func invalidateAffectedReads(
        projectID: Int
    ) async {
        for mode in GitLabIssueListMode.allCases {
            await client.invalidateCachedResponse(
                GitLabIssueEndpoints
                    .issues(for: mode)
            )
        }
        for endpoint in [
            HomeDashboardEndpoints
                .assignedIssues,
            HomeDashboardEndpoints
                .createdIssues,
        ] {
            await client
                .invalidateCachedResponse(
                    endpoint
                )
        }
        await client.invalidateCachedResponse(
            GitLabProjectEndpoints
                .projects(for: .recent)
        )
        await client.invalidateCachedResponse(
            HomeDashboardEndpoints
                .recentProjects
        )
        await client.invalidateCachedResponse(
            GitLabIssueEndpoints
                .projectIssues(
                    projectID: projectID,
                    state: .opened
                )
        )
    }

    private func loadPage<Item>(
        initial:
            GitLabAPIRequest<[Item]>,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<Item>
    where
        Item: Decodable & Sendable
    {
        let request:
            GitLabAPIPageRequest<[Item]> =
                if let nextPageURL {
                    .next(nextPageURL)
                } else {
                    .initial(initial)
                }
        let response = try await client
            .sendPage(request)
        return ResourcePage(
            items: response.value,
            nextPageURL:
                response.metadata.nextPageURL,
            totalCount:
                response.metadata.totalCount
        )
    }

    private func loadFirstPage<Item>(
        _ request:
            GitLabAPIRequest<[Item]>,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<Item>
            ) async -> Void
    ) async throws(ProviderError)
    where
        Item: Decodable & Sendable
    {
        try await client.loadPage(
            .initial(request),
            cachePolicy: .projects,
            refreshBehavior: refreshBehavior
        ) {
            await onPage(
                ResourcePageEvent(
                    apiResponse: $0
                )
            )
        }
    }
}
