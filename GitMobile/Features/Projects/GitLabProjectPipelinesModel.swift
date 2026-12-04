import Foundation
import Observation

@MainActor
@Observable
final class GitLabProjectPipelinesModel {
    let accountID: GitLabAccountID
    let projectID: Int
    let pipelines:
        PaginatedResourceModel<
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
        projectID: Int,
        loader: any GitLabProjectOverviewLoading,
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
        self.projectID = projectID
        self.accountScope = accountScope
        self.pollWaiter = pollWaiter
        updateHub = pipelineUpdates
        pipelines = PaginatedResourceModel(
            loadPage: {
                nextPageURL async throws(
                    ProviderError
                ) in
                guard
                    await accountScope.check()
                else {
                    throw .api(.cancelled)
                }
                let page =
                    try await loader
                    .loadPipelinesPage(
                        projectID: projectID,
                        after: nextPageURL
                    )
                guard
                    await accountScope.check()
                else {
                    throw .api(.cancelled)
                }
                return page
            },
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
        observePipelineUpdates(
            accountID: accountID
        )
    }

    /// Push-row updates: a detail screen retry, cancel or poll of one
    /// of this project's pipelines lands in the matching row by id
    /// without re-loading the list.
    private func observePipelineUpdates(
        accountID: GitLabAccountID
    ) {
        updateSubscription = updateHub.updates(
            accountID: accountID,
            projectID: projectID
        ) { [weak self] pipeline in
            self?.pipelines.reconcileItemIfPresent(
                pipeline
            )
        }
    }

    var authenticationFailure:
        ProviderError?
    {
        pipelines.authenticationFailure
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

    /// Lifecycle for a visible screen: load on first appearance and
    /// keep running pipelines fresh by polling. When the scene becomes
    /// active again a successful but stale last load (older than the
    /// screen-policy TTL) is revalidated once, so statuses restarts
    /// changed while the screen was away show up without waiting for
    /// the poll.
    func runVisible(
        isSceneActive: Bool
    ) async {
        guard
            isSceneActive,
            accountScope.check()
        else {
            return
        }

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
            && pipelines.authenticationFailure == nil
            && hasActivelyChangingPipelines
    }

    private var hasActivelyChangingPipelines: Bool {
        pipelines.items.contains {
            $0.status.isActivelyChanging
        }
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
}
