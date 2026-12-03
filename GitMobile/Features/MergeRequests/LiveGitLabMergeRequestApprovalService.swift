import Foundation

nonisolated protocol
    MergeRequestApprovalServing:
    Sendable
{
    func loadLatestMergeRequest(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequest

    func loadApprovalSummary(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary

    func loadApprovalDetails(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalDetailsAvailability

    func loadApprovalDetails(
        at route: GitLabMergeRequestRoute,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabMergeRequestApprovalDetailsAvailability
                >
            ) async -> Void
    ) async throws(ProviderError)

    func loadApprovalRule(
        at route: GitLabMergeRequestRoute,
        ruleID: Int
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalRule

    func loadMembersPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectMember
        >

    func approve(
        at route: GitLabMergeRequestRoute,
        sha: String
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary

    func unapprove(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary

    func updateApprovalRule(
        at route: GitLabMergeRequestRoute,
        ruleID: Int,
        replacement:
            GitLabMergeRequestApprovalRuleReplacement
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalRule
}

nonisolated struct
    LiveGitLabMergeRequestApprovalService:
    MergeRequestApprovalServing,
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
    func loadLatestMergeRequest(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequest
    {
        try await client.send(
            GitLabMergeRequestEndpoints
                .mergeRequest(at: route)
        )
    }

    @concurrent
    func loadApprovalSummary(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary
    {
        try await client.send(
            GitLabMergeRequestEndpoints
                .approvals(at: route)
        )
    }

    @concurrent
    func loadApprovalDetails(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalDetailsAvailability
    {
        do {
            return .available(
                try await client.send(
                    GitLabMergeRequestEndpoints
                        .approvalDetails(
                            at: route
                        )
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
    func loadApprovalDetails(
        at route: GitLabMergeRequestRoute,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabMergeRequestApprovalDetailsAvailability
                >
            ) async -> Void
    ) async throws(ProviderError) {
        do {
            try await client.loadResponse(
                GitLabMergeRequestEndpoints
                    .approvalDetails(at: route),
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
    func loadApprovalRule(
        at route: GitLabMergeRequestRoute,
        ruleID: Int
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalRule
    {
        try await client.send(
            GitLabMergeRequestEndpoints
                .approvalRule(
                    at: route,
                    ruleID: ruleID
                )
        )
    }

    @concurrent
    func loadMembersPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectMember
        >
    {
        let request:
            GitLabAPIPageRequest<
                [GitLabProjectMember]
            > =
                if let nextPageURL {
                    .next(nextPageURL)
                } else {
                    .initial(
                        GitLabProjectMemberEndpoints
                            .members(
                                projectID:
                                    projectID,
                                search: search
                            )
                    )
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

    @concurrent
    func approve(
        at route: GitLabMergeRequestRoute,
        sha: String
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary
    {
        let endpoint:
            GitLabAPIRequest<
                GitLabMergeRequestApprovalSummary
            >
        do {
            endpoint =
                try GitLabMergeRequestEndpoints
                    .approve(
                        at: route,
                        sha: sha
                    )
        } catch {
            throw .api(.invalidResponse)
        }

        return try await sendMutation(
            endpoint,
            route: route
        )
    }

    @concurrent
    func unapprove(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary
    {
        try await sendMutation(
            GitLabMergeRequestEndpoints
                .unapprove(at: route),
            route: route
        )
    }

    @concurrent
    func updateApprovalRule(
        at route: GitLabMergeRequestRoute,
        ruleID: Int,
        replacement:
            GitLabMergeRequestApprovalRuleReplacement
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalRule
    {
        let endpoint:
            GitLabAPIRequest<
                GitLabMergeRequestApprovalRule
            >
        do {
            endpoint =
                try GitLabMergeRequestEndpoints
                    .updateApprovalRule(
                        at: route,
                        ruleID: ruleID,
                        replacement:
                            replacement
                    )
        } catch {
            throw .api(.invalidResponse)
        }

        return try await sendMutation(
            endpoint,
            route: route,
            ruleID: ruleID
        )
    }
}

private nonisolated extension
    LiveGitLabMergeRequestApprovalService
{
    @concurrent
    func sendMutation<Response>(
        _ endpoint:
            GitLabAPIRequest<Response>,
        route:
            GitLabMergeRequestRoute,
        ruleID: Int? = nil
    ) async throws(ProviderError)
        -> Response
    {
        do {
            let response =
                try await client.send(
                    endpoint
                )
            await invalidateApprovalReads(
                at: route,
                ruleID: ruleID
            )
            return response
        } catch {
            if
                error.mutationDeliveryCertainty
                    == .deliveryUnknown
            {
                await invalidateApprovalReads(
                    at: route,
                    ruleID: ruleID
                )
            }
            throw error
        }
    }

    @concurrent
    func invalidateApprovalReads(
        at route:
            GitLabMergeRequestRoute,
        ruleID: Int?
    ) async {
        await client.invalidateCachedResponse(
            GitLabMergeRequestEndpoints
                .mergeRequest(at: route)
        )
        await client.invalidateCachedResponse(
            GitLabMergeRequestEndpoints
                .approvals(at: route)
        )
        await client.invalidateCachedResponse(
            GitLabMergeRequestEndpoints
                .approvalDetails(at: route)
        )
        if let ruleID {
            await client
                .invalidateCachedResponse(
                    GitLabMergeRequestEndpoints
                        .approvalRule(
                            at: route,
                            ruleID: ruleID
                        )
                )
        }
    }
}
