import Foundation

nonisolated protocol MergeRequestLoading: Sendable {
    func loadMergeRequestsPage(
        for mode: GitLabMergeRequestListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabMergeRequestPage

    func loadMergeRequestsFirstPage(
        for mode: GitLabMergeRequestListMode,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabMergeRequest
                >
            ) async -> Void
    ) async throws(ProviderError)

    func loadProjectMergeRequestsPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabMergeRequest>

    func loadProjectMergeRequestsFirstPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabMergeRequest
                >
            ) async -> Void
    ) async throws(ProviderError)

    func loadMergeRequest(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequest

    func loadMergeRequest(
        at route: GitLabMergeRequestRoute,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabMergeRequest
                >
            ) async -> Void
    ) async throws(ProviderError)
}

extension MergeRequestLoading {
    func loadProjectMergeRequestsPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabMergeRequest>
    {
        throw .api(.invalidResponse)
    }

    func loadProjectMergeRequestsFirstPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabMergeRequest
                >
            ) async -> Void
    ) async throws(ProviderError) {
        let page =
            try await loadProjectMergeRequestsPage(
                projectID: projectID,
                state: state,
                after: nil
            )
        await onPage(
            ResourcePageEvent(
                page: page,
                source: .network
            )
        )
    }

    func loadMergeRequestsFirstPage(
        for mode: GitLabMergeRequestListMode,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabMergeRequest
                >
            ) async -> Void
    ) async throws(ProviderError) {
        let page = try await loadMergeRequestsPage(
            for: mode,
            after: nil
        )
        await onPage(
            ResourcePageEvent(
                page: ResourcePage(
                    items: page.mergeRequests,
                    nextPageURL: page.nextPageURL
                ),
                source: .network
            )
        )
    }

    func loadMergeRequest(
        at route: GitLabMergeRequestRoute,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabMergeRequest
                >
            ) async -> Void
    ) async throws(ProviderError) {
        await onResponse(
            APIResponseEvent(
                value:
                    try await loadMergeRequest(
                        at: route
                    ),
                metadata: ResponseMetadata(),
                source: .network
            )
        )
    }
}

nonisolated protocol
    MergeRequestApprovalLoading:
    Sendable
{
    func loadMergeRequestApproval(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalAvailability

    func loadMergeRequestApproval(
        at route: GitLabMergeRequestRoute,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabMergeRequestApprovalAvailability
                >
            ) async -> Void
    ) async throws(ProviderError)
}

extension MergeRequestApprovalLoading {
    func loadMergeRequestApproval(
        at route: GitLabMergeRequestRoute,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabMergeRequestApprovalAvailability
                >
            ) async -> Void
    ) async throws(ProviderError) {
        await onResponse(
            APIResponseEvent(
                value:
                    try await loadMergeRequestApproval(
                        at: route
                    ),
                metadata: ResponseMetadata(),
                source: .network
            )
        )
    }
}

nonisolated struct GitLabMergeRequestDiffPage:
    Equatable,
    Sendable
{
    let files: [GitLabMergeRequestDiffFile]
    let nextPageURL: URL?
    let totalCount: Int?
}

nonisolated protocol MergeRequestDiffLoading:
    Sendable
{
    func loadMergeRequestDiffsPage(
        at route: GitLabMergeRequestRoute,
        headSHA: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabMergeRequestDiffPage

    func loadMergeRequestDiffsFirstPage(
        at route: GitLabMergeRequestRoute,
        headSHA: String,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabMergeRequestDiffFile
                >
            ) async -> Void
    ) async throws(ProviderError)
}

nonisolated protocol
    MergeRequestDiffSummaryLoading:
    Sendable
{
    func loadMergeRequestDiffSummary(
        mergeRequestID: Int
    ) async throws(ProviderError)
        -> GitLabMergeRequestDiffSummaryAvailability
}

extension MergeRequestDiffLoading {
    func loadMergeRequestDiffsFirstPage(
        at route: GitLabMergeRequestRoute,
        headSHA: String,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabMergeRequestDiffFile
                >
            ) async -> Void
    ) async throws(ProviderError) {
        let page = try await loadMergeRequestDiffsPage(
            at: route,
            headSHA: headSHA,
            after: nil
        )
        await onPage(
            ResourcePageEvent(
                page: ResourcePage(
                    items: page.files,
                    nextPageURL: page.nextPageURL,
                    totalCount: page.totalCount
                ),
                source: .network
            )
        )
    }
}

nonisolated struct LiveGitLabMergeRequestLoader:
    MergeRequestLoading,
    MergeRequestApprovalLoading,
    MergeRequestDiffLoading,
    MergeRequestDiffSummaryLoading,
    Sendable
{
    private let client:
        any GitLabPaginatedSessionRequestSending

    init(
        client: any GitLabPaginatedSessionRequestSending
    ) {
        self.client = client
    }

    @concurrent
    func loadMergeRequestsPage(
        for mode: GitLabMergeRequestListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabMergeRequestPage
    {
        let request: GitLabAPIPageRequest<
            [GitLabMergeRequest]
        > =
            if let nextPageURL {
                .next(nextPageURL)
            } else {
                .initial(
                    GitLabMergeRequestEndpoints
                        .mergeRequests(for: mode)
                )
            }
        let response = try await client.sendPage(request)

        return GitLabMergeRequestPage(
            mergeRequests: response.value,
            nextPageURL: response.metadata.nextPageURL
        )
    }

    @concurrent
    func loadMergeRequestsFirstPage(
        for mode: GitLabMergeRequestListMode,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabMergeRequest
                >
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadPage(
            .initial(
                GitLabMergeRequestEndpoints
                    .mergeRequests(for: mode)
            ),
            cachePolicy: .workList,
            refreshBehavior: refreshBehavior
        ) {
            await onPage(
                ResourcePageEvent(
                    apiResponse: $0
                )
            )
        }
    }

    @concurrent
    func loadProjectMergeRequestsPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabMergeRequest>
    {
        let request:
            GitLabAPIPageRequest<
                [GitLabMergeRequest]
            > =
                if let nextPageURL {
                    .next(nextPageURL)
                } else {
                    .initial(
                        GitLabMergeRequestEndpoints
                            .projectMergeRequests(
                                projectID:
                                    projectID,
                                state: state
                            )
                    )
                }
        let response =
            try await client.sendPage(request)

        return ResourcePage(
            items: response.value,
            nextPageURL:
                response.metadata.nextPageURL,
            totalCount:
                response.metadata.totalCount
        )
    }

    @concurrent
    func loadProjectMergeRequestsFirstPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabMergeRequest
                >
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadPage(
            .initial(
                GitLabMergeRequestEndpoints
                    .projectMergeRequests(
                        projectID: projectID,
                        state: state
                    )
            ),
            cachePolicy: .workList,
            refreshBehavior: refreshBehavior
        ) {
            await onPage(
                ResourcePageEvent(
                    apiResponse: $0
                )
            )
        }
    }

    @concurrent
    func loadMergeRequest(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequest
    {
        try await client.send(
            GitLabMergeRequestEndpoints.mergeRequest(
                at: route
            )
        )
    }

    @concurrent
    func loadMergeRequest(
        at route: GitLabMergeRequestRoute,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabMergeRequest
                >
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadResponse(
            GitLabMergeRequestEndpoints
                .mergeRequest(at: route),
            cachePolicy: .mergeRequestReadiness,
            refreshBehavior: refreshBehavior,
            onResponse: onResponse
        )
    }

    @concurrent
    func loadMergeRequestApproval(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalAvailability
    {
        do {
            return .available(
                try await client.send(
                    GitLabMergeRequestEndpoints
                        .approvals(at: route)
                )
            )
        } catch .api(.forbidden),
                .api(.notFound)
        {
            return .unavailable
        } catch {
            throw error
        }
    }

    @concurrent
    func loadMergeRequestApproval(
        at route: GitLabMergeRequestRoute,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabMergeRequestApprovalAvailability
                >
            ) async -> Void
    ) async throws(ProviderError) {
        do {
            try await client.loadResponse(
                GitLabMergeRequestEndpoints
                    .approvals(at: route),
                cachePolicy:
                    .mergeRequestReadiness,
                refreshBehavior:
                    refreshBehavior
            ) { event in
                await onResponse(
                    APIResponseEvent(
                        value:
                            .available(
                                event.value
                            ),
                        metadata:
                            event.metadata,
                        source: event.source,
                        cacheStoredAt:
                            event.cacheStoredAt
                    )
                )
            }
        } catch .api(.forbidden),
                .api(.notFound)
        {
            await onResponse(
                APIResponseEvent(
                    value: .unavailable,
                    metadata:
                        ResponseMetadata(),
                    source: .network
                )
            )
        } catch {
            throw error
        }
    }

    @concurrent
    func loadMergeRequestDiffsPage(
        at route: GitLabMergeRequestRoute,
        headSHA: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabMergeRequestDiffPage
    {
        let request: GitLabAPIPageRequest<
            [GitLabMergeRequestDiffFile]
        > =
            if let nextPageURL {
                .next(nextPageURL)
            } else {
                .initial(
                    GitLabMergeRequestDiffEndpoints
                        .diffs(
                            at: route,
                            headSHA: headSHA
                        )
                )
            }
        let response = try await client.sendPage(
            request
        )
        return GitLabMergeRequestDiffPage(
            files: response.value,
            nextPageURL:
                response.metadata.nextPageURL,
            totalCount:
                response.metadata.totalCount
        )
    }

    @concurrent
    func loadMergeRequestDiffsFirstPage(
        at route: GitLabMergeRequestRoute,
        headSHA: String,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabMergeRequestDiffFile
                >
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadPage(
            .initial(
                GitLabMergeRequestDiffEndpoints
                    .diffs(
                        at: route,
                        headSHA: headSHA
                    )
            ),
            cachePolicy: .mergeRequestDiffs,
            refreshBehavior: refreshBehavior
        ) {
            await onPage(
                ResourcePageEvent(
                    apiResponse: $0
                )
            )
        }
    }

    @concurrent
    func loadMergeRequestDiffSummary(
        mergeRequestID: Int
    ) async throws(ProviderError)
        -> GitLabMergeRequestDiffSummaryAvailability
    {
        let endpoint:
            GitLabAPIRequest<
                GitLabMergeRequestDiffSummaryGraphQLResponse
            >
        do {
            endpoint =
                try GitLabMergeRequestDiffSummaryEndpoint
                    .query(
                        mergeRequestID:
                            mergeRequestID
                    )
        } catch {
            throw .api(.invalidResponse)
        }
        let response =
            try await client.send(endpoint)
        guard
            let value =
                response.data?
                    .mergeRequest?
                    .diffStatsSummary,
            let additions = value.additions,
            let deletions = value.deletions,
            let changes = value.changes,
            let fileCount = value.fileCount,
            additions >= 0,
            deletions >= 0,
            changes >= 0,
            fileCount >= 0
        else {
            return .unavailable
        }

        return .available(
            GitLabMergeRequestDiffSummary(
                additions: additions,
                deletions: deletions,
                changes: changes,
                fileCount: fileCount
            )
        )
    }
}
