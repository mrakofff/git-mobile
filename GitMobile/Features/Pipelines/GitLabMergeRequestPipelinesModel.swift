import Foundation
import Observation

typealias GitLabPipelinePollWaiter =
    @Sendable () async throws -> Void

@MainActor
@Observable
final class GitLabMergeRequestPipelinesModel {
    let accountID: GitLabAccountID
    let route: GitLabMergeRequestRoute
    let pipelines:
        GitLabPaginatedResourceModel<
            GitLabPipeline,
            Int
        >

    @ObservationIgnored
    private let accountScope:
        GitLabPipelineAccountScope
    @ObservationIgnored
    private let pollWaiter:
        GitLabPipelinePollWaiter
    @ObservationIgnored
    private let updateHub:
        GitLabPipelineUpdateHub
    @ObservationIgnored
    private var updateSubscription:
        PipelineUpdateSubscription?
    @ObservationIgnored
    private var lastLoadedAt: Date?

    init(
        accountID: GitLabAccountID,
        route: GitLabMergeRequestRoute,
        loader: any GitLabPipelineLoading,
        pollWaiter:
            @escaping GitLabPipelinePollWaiter = {
                try await Task.sleep(
                    for: .seconds(15)
                )
            },
        pipelineUpdates:
            GitLabPipelineUpdateHub = .shared,
        isAccountCurrent:
            @escaping @MainActor () -> Bool
    ) {
        let accountScope =
            GitLabPipelineAccountScope(
                isCurrent: isAccountCurrent
            )
        self.accountID = accountID
        self.route = route
        self.accountScope = accountScope
        self.pollWaiter = pollWaiter
        updateHub = pipelineUpdates
        pipelines = Self.makePipelinesModel(
            route: route,
            loader: loader,
            accountScope: accountScope
        )
        observePipelineUpdates(
            accountID: accountID
        )
    }

    /// Push-row updates: a detail screen retry, cancel or poll has
    /// learned this merge request's pipeline's new state; the matching
    /// row takes it by id without re-loading the list. MR rows may
    /// carry `projectID == nil` pipelines, so the identity match
    /// stays id-only for list members.
    private func observePipelineUpdates(
        accountID: GitLabAccountID
    ) {
        updateSubscription = updateHub.updates(
            accountID: accountID,
            projectID: route.projectID
        ) { [weak self] pipeline in
            self?.pipelines.reconcileItemIfPresent(
                pipeline
            )
        }
    }

    var authenticationFailure:
        GitLabSessionClientError?
    {
        pipelines.authenticationFailure
    }

    var hasActivelyChangingPipelines: Bool {
        pipelines.items.contains {
            $0.status.isActivelyChanging
        }
    }

    func loadIfNeeded() async {
        guard accountScope.check() else {
            return
        }
        await pipelines.loadIfNeeded()
        lastLoadedAt = Date()
    }

    func refresh() async {
        guard accountScope.check() else {
            return
        }
        await pipelines.refresh()
        lastLoadedAt = Date()
    }

    func loadNextPageIfNeeded(
        after pipeline: GitLabPipeline
    ) async {
        guard accountScope.check() else {
            return
        }
        await pipelines.loadNextPageIfNeeded(
            after: pipeline
        )
    }

    func retryNextPage() async {
        guard accountScope.check() else {
            return
        }
        await pipelines.retryNextPage()
    }

    func reconcileCreatedPipeline(
        _ pipeline: GitLabPipeline
    ) {
        guard
            accountScope.check(),
            pipeline.projectID == nil
                || pipeline.projectID
                    == route.projectID
        else {
            return
        }
        pipelines.reconcileItemAtStart(
            pipeline,
            countAdjustmentIfInserted: 1
        )
    }

    func runVisible(
        isSceneActive: Bool
    ) async {
        guard
            isSceneActive,
            accountScope.check()
        else {
            return
        }

        // A reappearing screen revalidates a stale last load even when
        // nothing looks active: a pipeline restarted while the screen
        // was away is terminal here and moving on the server. The
        // staleness check must run before loadIfNeeded(), which marks
        // the last load as fresh.
        if
            pipelines.hasLoaded,
            !pipelines.isLoadingInitial,
            !pipelines.isRefreshing,
            PipelineScreenPolicy.isStale(
                since: lastLoadedAt,
                now: Date()
            )
        {
            await refresh()
        }

        await loadIfNeeded()

        while shouldPoll(
            isSceneActive: isSceneActive
        ) {
            do {
                try await pollWaiter()
                try Task.checkCancellation()
            } catch {
                return
            }

            guard shouldPoll(
                isSceneActive: isSceneActive
            ) else {
                return
            }

            await pipelines.refresh()
            lastLoadedAt = Date()
        }
    }

    private func shouldPoll(
        isSceneActive: Bool
    ) -> Bool {
        isSceneActive
            && !Task.isCancelled
            && accountScope.check()
            && authenticationFailure == nil
            && hasActivelyChangingPipelines
    }

    /// Test hook: marks the last successful load older than the
    /// screen-policy TTL.
    #if DEBUG
        func expireForTesting() {
            lastLoadedAt = Date(
                timeIntervalSinceNow:
                    -PipelineScreenPolicy
                    .revalidationTTL - 1
            )
        }
    #endif

    private static func makePipelinesModel(
        route: GitLabMergeRequestRoute,
        loader: any GitLabPipelineLoading,
        accountScope:
            GitLabPipelineAccountScope
    ) -> GitLabPaginatedResourceModel<
        GitLabPipeline,
        Int
    > {
        GitLabPaginatedResourceModel(
            loadPage: {
                nextPageURL async throws(
                    GitLabSessionClientError
                ) in
                guard
                    await accountScope.check()
                else {
                    throw .api(.cancelled)
                }

                let page =
                    try await loader
                    .loadMergeRequestPipelinesPage(
                        at: route,
                        after: nextPageURL
                    )

                guard
                    await accountScope.check()
                else {
                    throw .api(.cancelled)
                }
                return page
            },
            loadFirstPage: {
                refreshBehavior,
                onPage async throws(
                    GitLabSessionClientError
                ) in
                guard
                    await accountScope.check()
                else {
                    throw .api(.cancelled)
                }

                try await loader
                    .loadMergeRequestPipelinesFirstPage(
                        at: route,
                        refreshBehavior:
                            refreshBehavior
                    ) { event in
                        guard
                            await accountScope
                                .check()
                        else {
                            return
                        }
                        await onPage(event)
                    }

                guard
                    await accountScope.check()
                else {
                    throw .api(.cancelled)
                }
            },
            firstPageRefreshMode:
                .retainLoadedTail,
            identity: \.id,
            searchValues: {
                [
                    $0.name ?? "",
                    $0.ref,
                    $0.sha,
                    String($0.iid ?? $0.id),
                    $0.status.title,
                ]
            }
        )
    }
}
