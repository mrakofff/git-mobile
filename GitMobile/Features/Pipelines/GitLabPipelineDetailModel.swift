import Foundation
import Observation

nonisolated enum
    GitLabPipelineTestReportState:
    Equatable,
    Sendable
{
    case idle
    case loading
    case loaded(GitLabPipelineTestReport)
    /// The instance does not expose test reports
    /// (older self-hosted installs); the detail
    /// view falls back to failed jobs.
    case unavailable
    case failed(GitLabSessionClientError)
}

private actor GitLabPipelineTriggerCapabilityStore {
    private var capability =
        GitLabPipelineTriggerJobsCapability.preferred

    func current()
        -> GitLabPipelineTriggerJobsCapability
    {
        capability
    }

    func select(
        _ capability:
            GitLabPipelineTriggerJobsCapability
    ) {
        self.capability = capability
    }
}

@MainActor
@Observable
final class GitLabPipelineDetailModel {
    let accountID: GitLabAccountID
    let route: GitLabPipelineRoute
    let jobs:
        GitLabPaginatedResourceModel<
            GitLabPipelineJob,
            Int
        >
    let triggerJobs:
        GitLabPaginatedResourceModel<
            GitLabPipelineTriggerJob,
            Int
        >

    private(set) var pipelineState =
        GitLabResourceDetailState<
            GitLabPipeline
        >.idle
    private(set) var pipelineRefreshError:
        GitLabSessionClientError?
    private(set) var pipelineSource:
        GitLabAPIResponseSource?
    private(set) var pipelineCacheStoredAt: Date?
    private(set) var stages:
        [GitLabPipelineStage] = []
    private(set) var isProjectingStages = false
    private(set) var testReportState =
        GitLabPipelineTestReportState.idle

    @ObservationIgnored
    private let loader:
        any GitLabPipelineLoading
    @ObservationIgnored
    private let cacheLifetime:
        GitLabPipelineCacheLifetime
    @ObservationIgnored
    private let accountScope:
        GitLabPipelineAccountScope
    @ObservationIgnored
    private let triggerCapabilityStore =
        GitLabPipelineTriggerCapabilityStore()
    @ObservationIgnored
    private let pollWaiter:
        GitLabPipelinePollWaiter
    @ObservationIgnored
    private let settledPollWaiter:
        GitLabPipelinePollWaiter
    @ObservationIgnored
    private let updateHub:
        GitLabPipelineUpdateHub
    @ObservationIgnored
    private var pipelineGeneration:
        UInt64 = 0
    @ObservationIgnored
    private var projectionGeneration:
        UInt64 = 0
    @ObservationIgnored
    private var isLoadingPipeline = false
    @ObservationIgnored
    private var testReportGeneration:
        UInt64 = 0
    @ObservationIgnored
    private var isLoadingTestReport = false
    @ObservationIgnored
    private var lastLoadedAt: Date?

    init(
        accountID: GitLabAccountID,
        route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        loader: any GitLabPipelineLoading,
        pollWaiter:
            @escaping GitLabPipelinePollWaiter = {
                try await Task.sleep(
                    for: .seconds(15)
                )
            },
        settledPollWaiter:
            @escaping GitLabPipelinePollWaiter = {
                try await Task.sleep(
                    for: .seconds(45)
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
        self.cacheLifetime = cacheLifetime
        self.loader = loader
        self.pollWaiter = pollWaiter
        self.settledPollWaiter = settledPollWaiter
        updateHub = pipelineUpdates
        self.accountScope = accountScope
        jobs = Self.makeJobsModel(
            route: route,
            cacheLifetime: cacheLifetime,
            loader: loader,
            accountScope: accountScope
        )
        triggerJobs =
            Self.makeTriggerJobsModel(
                route: route,
                cacheLifetime: cacheLifetime,
                loader: loader,
                accountScope: accountScope,
                capabilityStore:
                    triggerCapabilityStore
            )
    }

    var pipeline: GitLabPipeline? {
        guard
            case let .loaded(pipeline) =
                pipelineState
        else {
            return nil
        }
        return pipeline
    }

    var authenticationFailure:
        GitLabSessionClientError?
    {
        if
            pipelineRefreshError?
                .requiresReauthentication == true
        {
            return pipelineRefreshError
        }
        if
            case let .failed(error) =
                pipelineState,
            error.requiresReauthentication
        {
            return error
        }
        return jobs.authenticationFailure
            ?? triggerJobs.authenticationFailure
    }

    var hasActivelyChangingContent: Bool {
        pipeline?.status.isActivelyChanging
            == true
            || jobs.items.contains {
                $0.status.isActivelyChanging
            }
            || triggerJobs.items.contains {
                $0.status.isActivelyChanging
            }
    }

    var isRefreshing: Bool {
        isLoadingPipeline
            || jobs.isRefreshing
            || jobs.isLoadingInitial
            || triggerJobs.isRefreshing
            || triggerJobs.isLoadingInitial
    }

    func loadIfNeeded() async {
        guard accountScope.check() else {
            return
        }

        async let pipelineLoad: Void =
            loadPipelineIfNeeded()
        async let jobsLoad: Void =
            jobs.loadIfNeeded()
        async let triggerJobsLoad: Void =
            triggerJobs.loadIfNeeded()
        _ = await (
            pipelineLoad,
            jobsLoad,
            triggerJobsLoad
        )
        await projectStages()
        await refreshTestReportIfNeeded()
        lastLoadedAt = Date()
    }

    func refresh() async {
        guard accountScope.check() else {
            return
        }

        async let pipelineLoad: Void =
            loadPipeline(
                refreshBehavior: .always
            )
        async let jobsLoad: Void =
            jobs.refresh()
        async let triggerJobsLoad: Void =
            triggerJobs.refresh()
        _ = await (
            pipelineLoad,
            jobsLoad,
            triggerJobsLoad
        )
        await projectStages()
        await refreshTestReportIfNeeded()
        lastLoadedAt = Date()
    }
    func loadNextJobsPageIfNeeded(
        after job: GitLabPipelineJob
    ) async {
        guard accountScope.check() else {
            return
        }
        await jobs.loadNextPageIfNeeded(
            after: job
        )
        await projectStages()
    }

    func retryJobsNextPage() async {
        guard accountScope.check() else {
            return
        }
        await jobs.retryNextPage()
        await projectStages()
    }

    func loadNextTriggerJobsPageIfNeeded(
        after job: GitLabPipelineTriggerJob
    ) async {
        guard accountScope.check() else {
            return
        }
        await triggerJobs.loadNextPageIfNeeded(
            after: job
        )
        await projectStages()
    }

    func retryTriggerJobsNextPage() async {
        guard accountScope.check() else {
            return
        }
        await triggerJobs.retryNextPage()
        await projectStages()
    }

    func retryTestReport() async {
        guard accountScope.check() else {
            return
        }
        await loadTestReport(refreshBehavior: .always)
    }

    private func refreshTestReportIfNeeded() async {
        // Test reports matter only while jobs can
        // expose failures; skip loading otherwise.
        guard
            stages.contains(where: {
                $0.rows.contains {
                    $0.status.rawValue == "failed"
                }
            })
        else {
            testReportState = .idle
            return
        }
        await loadTestReport(
            refreshBehavior: .ifStale
        )
    }

    private func loadTestReport(
        refreshBehavior:
            GitLabCacheRefreshBehavior
    ) async {
        guard
            accountScope.check(),
            !isLoadingTestReport
        else {
            return
        }

        testReportGeneration &+= 1
        let generation = testReportGeneration
        isLoadingTestReport = true
        if case .idle = testReportState {
            testReportState = .loading
        }

        defer {
            if testReportGeneration == generation
            {
                isLoadingTestReport = false
            }
        }

        do {
            let report = try await loader
                .loadPipelineTestReport(at: route)
            guard
                !Task.isCancelled,
                accountScope.check(),
                testReportGeneration == generation
            else {
                return
            }
            testReportState = .loaded(report)
        } catch {
            guard
                !Task.isCancelled,
                error != .api(.cancelled),
                accountScope.check(),
                testReportGeneration == generation
            else {
                return
            }
            if case GitLabSessionClientError
                .api(.notFound) = error
            {
                testReportState = .unavailable
            } else if
                case .unavailable = testReportState
            {
                // Keep the "not exposed by instance"
                // state stable across failures.
            } else {
                testReportState = .failed(error)
            }
        }
    }

    func reconcileActionPipeline(
        _ pipeline: GitLabPipeline
    ) {
        guard
            accountScope.check(),
            pipeline.id == route.pipelineID,
            pipeline.projectID == nil
                || pipeline.projectID
                    == route.projectID
        else {
            return
        }
        pipelineGeneration &+= 1
        pipelineState = .loaded(pipeline)
        pipelineRefreshError = nil
        pipelineSource = .network
        pipelineCacheStoredAt = nil
        updateHub.publish(
            pipeline,
            accountID: accountID,
            source: .network
        )
    }
    func reconcileActionJob(
        _ job: GitLabPipelineJob
    ) async {
        guard
            accountScope.check(),
            Self.job(
                job,
                belongsTo: route
            )
        else {
            return
        }
        jobs.reconcileItem(
            job,
            countAdjustmentIfInserted: 1,
            keepsAtEndUntilLoaded: true
        )
        await projectStages()
    }

    func reconcileActionTriggerJob(
        _ triggerJob:
            GitLabPipelineTriggerJob
    ) async {
        guard
            accountScope.check(),
            Self.triggerJob(
                triggerJob,
                belongsTo: route
            )
        else {
            return
        }
        triggerJobs.reconcileItem(
            triggerJob,
            countAdjustmentIfInserted: 1,
            keepsAtEndUntilLoaded: true
        )
        await projectStages()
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

        await withTaskGroup(
            of: Void.self
        ) { group in
            group.addTask {
                await self
                    .observeStageRevisions()
            }
            group.addTask {
                await self.loadAndPoll(
                    isSceneActive:
                        isSceneActive
                )
            }

            // The visible run lives as long as the poll
            // loop: the stage observer is a listener for
            // that whole span, not a peer that can end
            // the run early (its stream can yield its
            // first element immediately, which would
            // otherwise cancel the load-and-poll half
            // before it starts).
            while await group.next() != nil {}
        }
    }

    private func loadAndPoll(
        isSceneActive: Bool
    ) async {
        await revalidateStalePipeline()
        await loadIfNeeded()

        while shouldPoll(
            isSceneActive: isSceneActive
        ) {
            let isSettledPoll =
                !hasActivelyChangingContent
            do {
                // A settled (terminal) screen keeps an eye on the
                // pipeline with a slow lightweight status check:
                // a restart elsewhere turns it active again, and
                // the fast poll takes over.
                if isSettledPoll {
                    try await settledPollWaiter()
                } else {
                    try await pollWaiter()
                }
                try Task.checkCancellation()
            } catch {
                return
            }

            guard shouldPoll(
                isSceneActive: isSceneActive
            ) else {
                return
            }
            if hasActivelyChangingContent {
                await refresh()
            } else {
                await refreshSettledPipeline()
            }
        }
    }

    /// A lightweight status check of a settled screen: only the
    /// pipeline response, no jobs or trigger jobs re-download.
    private func refreshSettledPipeline() async {
        guard
            accountScope.check(),
            !isLoadingPipeline
        else {
            return
        }
        await loadPipeline(refreshBehavior: .ifStale)
    }

    /// A reappearing scene revalidates a stale last load even when
    /// nothing looks active: a pipeline restarted while the screen was
    /// away is terminal here and moving on the server.
    private func revalidateStalePipeline() async {
        guard
            pipelineState != .idle,
            pipelineState != .loading,
            !isLoadingPipeline,
            PipelineScreenPolicy.isStale(
                since: lastLoadedAt,
                now: Date()
            )
        else {
            return
        }
        await refresh()
    }

    private func shouldPoll(
        isSceneActive: Bool
    ) -> Bool {
        isSceneActive
            && !Task.isCancelled
            && accountScope.check()
            && authenticationFailure == nil
            && (hasActivelyChangingContent
                || pipeline?.status.isTerminal == true)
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

    /// Test hook: the visible run's revalidation step alone.
    #if DEBUG
        func loadAndPollForTesting() async {
            await revalidateStalePipeline()
        }
    #endif

    private func loadPipelineIfNeeded() async {
        guard pipelineState == .idle else {
            return
        }
        await loadPipeline(
            refreshBehavior:
                PipelineScreenPolicy
                .firstOpenBehavior(cacheLifetime)
        )
    }

    private func loadPipeline(
        refreshBehavior:
            GitLabCacheRefreshBehavior
    ) async {
        guard
            accountScope.check(),
            !isLoadingPipeline
        else {
            return
        }

        pipelineGeneration &+= 1
        let generation =
            pipelineGeneration
        let previousState = pipelineState
        let previousRefreshError =
            pipelineRefreshError
        let previousSource = pipelineSource
        let previousCacheStoredAt =
            pipelineCacheStoredAt
        if pipeline == nil {
            pipelineState = .loading
        }
        pipelineRefreshError = nil
        isLoadingPipeline = true

        defer {
            if
                pipelineGeneration
                    == generation
            {
                isLoadingPipeline = false
            }
        }

        do {
            try await loader.loadPipeline(
                at: route,
                cacheLifetime: cacheLifetime,
                refreshBehavior:
                    refreshBehavior
            ) { [weak self] event in
                await self?.applyPipeline(
                    event,
                    generation: generation
                )
            }

            guard
                !Task.isCancelled,
                accountScope.check(),
                pipelineGeneration
                    == generation
            else {
                restorePipelineState(
                    state: previousState,
                    refreshError:
                        previousRefreshError,
                    source: previousSource,
                    cacheStoredAt:
                        previousCacheStoredAt,
                    generation: generation
                )
                return
            }
        } catch {
            guard
                !Task.isCancelled,
                error != .api(.cancelled),
                accountScope.check(),
                pipelineGeneration
                    == generation
            else {
                restorePipelineState(
                    state: previousState,
                    refreshError:
                        previousRefreshError,
                    source: previousSource,
                    cacheStoredAt:
                        previousCacheStoredAt,
                    generation: generation
                )
                return
            }

            if pipeline == nil {
                pipelineState =
                    .failed(error)
            } else {
                pipelineRefreshError = error
            }
        }
    }

    private func applyPipeline(
        _ event:
            GitLabAPIResponseEvent<
                GitLabPipeline
            >,
        generation: UInt64
    ) {
        guard
            !Task.isCancelled,
            accountScope.check(),
            pipelineGeneration == generation
        else {
            return
        }
        pipelineState =
            .loaded(event.value)
        pipelineRefreshError = nil
        pipelineSource = event.source
        pipelineCacheStoredAt =
            event.cacheStoredAt
        guard
            event.source == .network
        else {
            return
        }
        updateHub.publish(
            event.value,
            accountID: accountID,
            source: .network
        )
    }

    private func restorePipelineState(
        state:
            GitLabResourceDetailState<
                GitLabPipeline
            >,
        refreshError:
            GitLabSessionClientError?,
        source: GitLabAPIResponseSource?,
        cacheStoredAt: Date?,
        generation: UInt64
    ) {
        guard
            pipelineGeneration == generation
        else {
            return
        }
        pipelineState = state
        pipelineRefreshError =
            refreshError
        pipelineSource = source
        pipelineCacheStoredAt =
            cacheStoredAt
    }

    private func observeStageRevisions() async {
        for await revisions in Observations({
            (
                self.jobs.contentRevision,
                self.triggerJobs.contentRevision
            )
        }) {
            guard
                !Task.isCancelled,
                accountScope.check()
            else {
                return
            }
            _ = revisions
            await projectStages()
        }
    }

    private func projectStages() async {
        guard accountScope.check() else {
            return
        }
        projectionGeneration &+= 1
        let generation =
            projectionGeneration
        let jobs = jobs.items
        let triggerJobs =
            triggerJobs.items
        isProjectingStages = true

        let projected =
            await GitLabPipelineStageProjector
            .project(
                jobs: jobs,
                triggerJobs: triggerJobs
            )

        guard
            !Task.isCancelled,
            accountScope.check(),
            projectionGeneration
                == generation
        else {
            if
                projectionGeneration
                    == generation
            {
                isProjectingStages = false
            }
            return
        }
        stages = projected
        isProjectingStages = false
    }

    private static func makeJobsModel(
        route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        loader: any GitLabPipelineLoading,
        accountScope:
            GitLabPipelineAccountScope
    ) -> GitLabPaginatedResourceModel<
        GitLabPipelineJob,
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
                    .loadPipelineJobsPage(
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
                    .loadPipelineJobsFirstPage(
                        at: route,
                        cacheLifetime:
                            cacheLifetime,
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
                    $0.name,
                    $0.stage,
                    $0.status.title,
                    $0.ref ?? "",
                    String($0.id),
                ]
            }
        )
    }

    private static func makeTriggerJobsModel(
        route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        loader: any GitLabPipelineLoading,
        accountScope:
            GitLabPipelineAccountScope,
        capabilityStore:
            GitLabPipelineTriggerCapabilityStore
    ) -> GitLabPaginatedResourceModel<
        GitLabPipelineTriggerJob,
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
                let capability =
                    await capabilityStore
                    .current()
                let result =
                    try await loader
                    .loadPipelineTriggerJobsPage(
                        at: route,
                        capability: capability,
                        after: nextPageURL
                    )
                guard
                    await accountScope.check()
                else {
                    throw .api(.cancelled)
                }
                await capabilityStore.select(
                    result.capability
                )
                return result.page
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
                let capability =
                    await capabilityStore
                    .current()
                let selected =
                    try await loader
                    .loadPipelineTriggerJobsFirstPage(
                        at: route,
                        capability: capability,
                        cacheLifetime:
                            cacheLifetime,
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
                await capabilityStore.select(
                    selected
                )
            },
            firstPageRefreshMode:
                .retainLoadedTail,
            identity: \.id,
            searchValues: {
                [
                    $0.name,
                    $0.stage,
                    $0.status.title,
                    String($0.id),
                    $0.downstreamPipeline?
                        .ref ?? "",
                ]
            }
        )
    }

    private static func job(
        _ job: GitLabPipelineJob,
        belongsTo route:
            GitLabPipelineRoute
    ) -> Bool {
        guard let pipeline = job.pipeline else {
            return true
        }
        return pipeline.id == route.pipelineID
            && (
                pipeline.projectID == nil
                    || pipeline.projectID
                        == route.projectID
            )
    }

    private static func triggerJob(
        _ triggerJob:
            GitLabPipelineTriggerJob,
        belongsTo route:
            GitLabPipelineRoute
    ) -> Bool {
        guard
            let pipeline =
                triggerJob.pipeline
        else {
            return true
        }
        return pipeline.id
            == route.pipelineID
            && (
                pipeline.projectID == nil
                    || pipeline.projectID
                        == route.projectID
            )
    }
}
