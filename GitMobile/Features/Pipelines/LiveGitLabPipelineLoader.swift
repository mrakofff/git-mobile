import Foundation

/// Provider-neutral policy for pipeline screens: how long a visible
/// screen may keep serving previously loaded data, and when a screen
/// shown again must revalidate instead. Models consult it; providers
/// never add their own rules — they only carry out the requested
/// `CacheRefreshBehavior` and normalize restarts into an ordinary
/// `GitLabPipeline`.
nonisolated enum PipelineScreenPolicy {
    /// A screen shown again revalidates its data when the last
    /// successful load is older than this.
    static let revalidationTTL: TimeInterval = 30

    static func isStale(
        since lastLoadedAt: Date?,
        now: Date
    ) -> Bool {
        guard let lastLoadedAt else {
            return true
        }
        return now.timeIntervalSince(lastLoadedAt)
            > revalidationTTL
    }

    /// The load behavior of a screen's first appearance. A completed
    /// pipeline's cache may be minutes old (its `freshFor` is 5 min),
    /// so a pipeline that was terminal when the screen last saw it can
    /// have been restarted in the meantime: the first open revalidates
    /// instead of trusting a fresh cache entry. The active window's
    /// 15-second cache is short enough for an ordinary stale check.
    static func firstOpenBehavior(
        _ cacheLifetime: GitLabPipelineCacheLifetime
    ) -> CacheRefreshBehavior {
        switch cacheLifetime {
        case .completed: .always
        case .active: .ifStale
        }
    }
}

/// Where a pipeline update came from, so list models only apply
/// updates that are fresher than the response they already carry.
nonisolated enum GitLabPipelineUpdateSource:
    Equatable,
    Sendable
{
    /// The provider returned the pipeline while executing an action
    /// (retry, cancel) or a fresh load: authoritative.
    case network
    /// A cache validation reply: still a server answer, but at an
    /// older point in time than `.network`.
    case cache
}

/// Provider-neutral in-memory channel for pipeline updates. Screens
/// that learn a pipeline's new state (a detail screen after retry or
/// cancel, a poll refresh) publish it here by identity; list screens
/// (a project's, a merge request's, Home) apply matching entries to
/// their rows by id without re-loading the list.
///
/// Keyed by account so another account's data never leaks into a
/// screen. Values carry the time they were fetched, and a stale
/// update never overwrites a fresher one.
@MainActor
final class GitLabPipelineUpdateHub {
    nonisolated struct Key:
        Hashable,
        Sendable
    {
        let accountID: AccountID
        let projectID: Int
        let pipelineID: Int
    }

    private struct Entry {
        let pipeline: GitLabPipeline
        let fetchedAt: Date
        let source: GitLabPipelineUpdateSource
    }

    fileprivate typealias PipelineUpdateHandler =
        @MainActor @Sendable (
            GitLabPipeline,
            Key
        ) -> Void

    static let shared = GitLabPipelineUpdateHub()

    private var entries: [Key: Entry] = [:]
    private var subscribers:
        [UUID: PipelineUpdateHandler] = [:]

    func publish(
        _ pipeline: GitLabPipeline,
        accountID: AccountID,
        source: GitLabPipelineUpdateSource
    ) {
        guard
            let projectID = pipeline.projectID
        else {
            return
        }
        let key = Key(
            accountID: accountID,
            projectID: projectID,
            pipelineID: pipeline.id
        )
        let fetchedAt = Date()
        if
            let existing = entries[key],
            existing.fetchedAt > fetchedAt,
            existing.source == source
        {
            return
        }
        entries[key] = Entry(
            pipeline: pipeline,
            fetchedAt: fetchedAt,
            source: source
        )
        for subscribe in subscribers.values {
            MainActor.assumeIsolated {
                subscribe(pipeline, key)
            }
        }
    }

    /// The latest pipeline known for the key, if any.
    func pipeline(for key: Key) -> GitLabPipeline? {
        entries[key]?.pipeline
    }

    /// Observes updates for a project's pipelines. The handler runs
    /// on the main actor; the returned token ends the subscription.
    func updates(
        accountID: AccountID,
        projectID: Int,
        onUpdate: @escaping @MainActor @Sendable (
            GitLabPipeline
        ) -> Void
    ) -> PipelineUpdateSubscription {
        let keyProjectID = projectID
        let subscriptionID = UUID()
        subscribers[subscriptionID] = { pipeline, key in
            guard
                key.accountID == accountID,
                key.projectID
                    == keyProjectID
            else {
                return
            }
            onUpdate(pipeline)
        }
        return PipelineUpdateSubscription(
            hub: self,
            id: subscriptionID
        )
    }

    /// Observes every pipeline update of an account (no project
    /// filter), for screens that mix projects like Home.
    func updates(
        accountID: AccountID,
        onUpdate: @escaping @MainActor @Sendable (
            GitLabPipeline
        ) -> Void
    ) -> PipelineUpdateSubscription {
        let subscriptionID = UUID()
        subscribers[subscriptionID] = { pipeline, key in
            guard key.accountID == accountID
            else {
                return
            }
            onUpdate(pipeline)
        }
        return PipelineUpdateSubscription(
            hub: self,
            id: subscriptionID
        )
    }

    fileprivate func unsubscribe(id: UUID) {
        subscribers.removeValue(forKey: id)
    }

    #if DEBUG
        func resetForTesting() {
            entries = [:]
            subscribers = [:]
        }
    #endif
}

/// A live subscription to `GitLabPipelineUpdateHub`; dropping it
/// unsubscribes.
@MainActor
final class PipelineUpdateSubscription {
    private weak var hub: GitLabPipelineUpdateHub?
    private let id: UUID

    fileprivate init(
        hub: GitLabPipelineUpdateHub,
        id: UUID
    ) {
        self.hub = hub
        self.id = id
    }

    deinit {
        MainActor.assumeIsolated {
            hub?.unsubscribe(id: id)
        }
    }
}

nonisolated enum GitLabPipelineCacheLifetime:
    Equatable,
    Sendable
{
    case active
    case completed

    var policy: GitLabResponseCachePolicy {
        switch self {
        case .active:
            .pipelineActive
        case .completed:
            .pipelineCompleted
        }
    }
}

nonisolated enum GitLabPipelineTriggerJobsCapability:
    Equatable,
    Sendable
{
    case preferred
    case legacy
}

nonisolated struct GitLabPipelineTriggerJobsPage:
    Sendable
{
    let page:
        ResourcePage<
            GitLabPipelineTriggerJob
        >
    let capability:
        GitLabPipelineTriggerJobsCapability
}

nonisolated protocol PipelineLoading:
    Sendable
{
    func loadMergeRequestPipelinesPage(
        at route: GitLabMergeRequestRoute,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipeline>

    func loadMergeRequestPipelinesFirstPage(
        at route: GitLabMergeRequestRoute,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabPipeline
                >
            ) async -> Void
    ) async throws(ProviderError)

    func loadPipeline(
        at route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabPipeline
                >
            ) async -> Void
    ) async throws(ProviderError)

    func loadPipelineJobsPage(
        at route: GitLabPipelineRoute,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipelineJob>

    func loadPipelineJobsFirstPage(
        at route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabPipelineJob
                >
            ) async -> Void
    ) async throws(ProviderError)

    func loadPipelineTriggerJobsPage(
        at route: GitLabPipelineRoute,
        capability:
            GitLabPipelineTriggerJobsCapability,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJobsPage

    func loadPipelineTriggerJobsFirstPage(
        at route: GitLabPipelineRoute,
        capability:
            GitLabPipelineTriggerJobsCapability,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabPipelineTriggerJob
                >
            ) async -> Void
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJobsCapability

    func loadPipelineTestReport(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipelineTestReport

    func loadJob(
        projectID: Int,
        jobID: Int
    ) async throws(ProviderError)
        -> GitLabPipelineJob
}

nonisolated struct LiveGitLabPipelineLoader:
    PipelineLoading,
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
    func loadMergeRequestPipelinesPage(
        at route: GitLabMergeRequestRoute,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipeline>
    {
        let request:
            GitLabAPIPageRequest<[GitLabPipeline]>
        if let nextPageURL {
            request = .next(nextPageURL)
        } else {
            guard
                let endpoint =
                    GitLabPipelineEndpoints
                    .mergeRequestPipelines(
                        at: route
                    )
            else {
                throw .api(.invalidResponse)
            }
            request = .initial(endpoint)
        }

        let response = try await client.sendPage(
            request
        )
        guard
            Self.pipelines(
                response.value,
                belongToProject:
                    route.projectID
            )
        else {
            throw .api(.invalidResponse)
        }
        return ResourcePage(
            items: response.value,
            nextPageURL:
                response.metadata.nextPageURL,
            totalCount:
                response.metadata.totalCount
        )
    }

    @concurrent
    func loadMergeRequestPipelinesFirstPage(
        at route: GitLabMergeRequestRoute,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabPipeline
                >
            ) async -> Void
    ) async throws(ProviderError) {
        guard
            let endpoint =
                GitLabPipelineEndpoints
                .mergeRequestPipelines(at: route)
        else {
            throw .api(.invalidResponse)
        }
        let validation =
            PipelineResponseValidation()

        try await client.loadPage(
            .initial(endpoint),
            cachePolicy: .pipelineActive,
            refreshBehavior: refreshBehavior
        ) { event in
            guard
                Self.pipelines(
                    event.value,
                    belongToProject:
                        route.projectID
                )
            else {
                await validation.reject()
                return
            }
            await onPage(
                ResourcePageEvent(
                    apiResponse: event
                )
            )
        }
        guard await validation.isValid else {
            throw .api(.invalidResponse)
        }
    }

    @concurrent
    func loadPipeline(
        at route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabPipeline
                >
            ) async -> Void
    ) async throws(ProviderError) {
        let validation =
            PipelineResponseValidation()

        try await client.loadResponse(
            GitLabPipelineEndpoints.pipeline(
                at: route
            ),
            cachePolicy: cacheLifetime.policy,
            refreshBehavior: refreshBehavior
        ) { event in
            guard
                Self.pipeline(
                    event.value,
                    matches: route
                )
            else {
                await validation.reject()
                return
            }
            await onResponse(event)
        }
        guard await validation.isValid else {
            throw .api(.invalidResponse)
        }
    }

    @concurrent
    func loadPipelineJobsPage(
        at route: GitLabPipelineRoute,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipelineJob>
    {
        let request:
            GitLabAPIPageRequest<
                [GitLabPipelineJob]
            > =
            if let nextPageURL {
                .next(nextPageURL)
            } else {
                .initial(
                    GitLabPipelineEndpoints.jobs(
                        at: route
                    )
                )
            }
        let response = try await client.sendPage(
            request
        )
        guard
            Self.jobs(
                response.value,
                match: route
            )
        else {
            throw .api(.invalidResponse)
        }
        return ResourcePage(
            items: response.value,
            nextPageURL:
                response.metadata.nextPageURL,
            totalCount:
                response.metadata.totalCount
        )
    }

    @concurrent
    func loadPipelineJobsFirstPage(
        at route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabPipelineJob
                >
            ) async -> Void
    ) async throws(ProviderError) {
        let validation =
            PipelineResponseValidation()

        try await client.loadPage(
            .initial(
                GitLabPipelineEndpoints.jobs(
                    at: route
                )
            ),
            cachePolicy: cacheLifetime.policy,
            refreshBehavior: refreshBehavior
        ) { event in
            guard
                Self.jobs(
                    event.value,
                    match: route
                )
            else {
                await validation.reject()
                return
            }
            await onPage(
                ResourcePageEvent(
                    apiResponse: event
                )
            )
        }
        guard await validation.isValid else {
            throw .api(.invalidResponse)
        }
    }

    @concurrent
    func loadPipelineTriggerJobsPage(
        at route: GitLabPipelineRoute,
        capability:
            GitLabPipelineTriggerJobsCapability,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJobsPage
    {
        if let nextPageURL {
            let response:
                GitLabAPIResponse<
                    [GitLabPipelineTriggerJob]
                > =
                try await client.sendPage(
                    .next(nextPageURL)
                )
            return try Self.triggerJobsPage(
                response,
                route: route,
                capability: capability
            )
        }

        do {
            return try await loadInitialTriggerJobsPage(
                at: route,
                capability: capability
            )
        } catch
            ProviderError.api(.notFound)
            where capability == .preferred
        {
            return try await loadInitialTriggerJobsPage(
                at: route,
                capability: .legacy
            )
        }
    }

    @concurrent
    func loadPipelineTriggerJobsFirstPage(
        at route: GitLabPipelineRoute,
        capability:
            GitLabPipelineTriggerJobsCapability,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabPipelineTriggerJob
                >
            ) async -> Void
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJobsCapability
    {
        do {
            try await loadInitialTriggerJobsFirstPage(
                at: route,
                capability: capability,
                cacheLifetime: cacheLifetime,
                refreshBehavior:
                    refreshBehavior,
                onPage: onPage
            )
            return capability
        } catch
            ProviderError.api(.notFound)
            where capability == .preferred
        {
            try await loadInitialTriggerJobsFirstPage(
                at: route,
                capability: .legacy,
                cacheLifetime: cacheLifetime,
                refreshBehavior:
                    refreshBehavior,
                onPage: onPage
            )
            return .legacy
        }
    }

    @concurrent
    private func loadInitialTriggerJobsPage(
        at route: GitLabPipelineRoute,
        capability:
            GitLabPipelineTriggerJobsCapability
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJobsPage
    {
        let response:
            GitLabAPIResponse<
                [GitLabPipelineTriggerJob]
            > =
            try await client.sendPage(
                .initial(
                    Self.triggerJobsEndpoint(
                        at: route,
                        capability: capability
                    )
                )
            )
        return try Self.triggerJobsPage(
            response,
            route: route,
            capability: capability
        )
    }

    @concurrent
    private func loadInitialTriggerJobsFirstPage(
        at route: GitLabPipelineRoute,
        capability:
            GitLabPipelineTriggerJobsCapability,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabPipelineTriggerJob
                >
            ) async -> Void
    ) async throws(ProviderError) {
        let validation =
            PipelineResponseValidation()

        try await client.loadPage(
            .initial(
                Self.triggerJobsEndpoint(
                    at: route,
                    capability: capability
                )
            ),
            cachePolicy: cacheLifetime.policy,
            refreshBehavior: refreshBehavior
        ) { event in
            guard
                Self.triggerJobs(
                    event.value,
                    match: route
                )
            else {
                await validation.reject()
                return
            }
            await onPage(
                ResourcePageEvent(
                    apiResponse: event
                )
            )
        }
        guard await validation.isValid else {
            throw .api(.invalidResponse)
        }
    }

    @concurrent
    func loadPipelineTestReport(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipelineTestReport
    {
        try await client.send(
            GitLabPipelineEndpoints.testReport(
                at: route
            )
        )
    }

    @concurrent
    func loadJob(
        projectID: Int,
        jobID: Int
    ) async throws(ProviderError)
        -> GitLabPipelineJob
    {
        try await client.send(
            GitLabPipelineEndpoints.job(
                projectID: projectID,
                jobID: jobID
            )
        )
    }

    private static func triggerJobsEndpoint(
        at route: GitLabPipelineRoute,
        capability:
            GitLabPipelineTriggerJobsCapability
    ) -> GitLabAPIRequest<
        [GitLabPipelineTriggerJob]
    > {
        switch capability {
        case .preferred:
            GitLabPipelineEndpoints.triggerJobs(
                at: route
            )
        case .legacy:
            GitLabPipelineEndpoints
                .legacyTriggerJobs(at: route)
        }
    }

    private static func triggerJobsPage(
        _ response:
            GitLabAPIResponse<
                [GitLabPipelineTriggerJob]
            >,
        route: GitLabPipelineRoute,
        capability:
            GitLabPipelineTriggerJobsCapability
    ) throws(ProviderError)
        -> GitLabPipelineTriggerJobsPage
    {
        guard
            triggerJobs(
                response.value,
                match: route
            )
        else {
            throw .api(.invalidResponse)
        }
        return GitLabPipelineTriggerJobsPage(
            page:
                ResourcePage(
                    items: response.value,
                    nextPageURL:
                        response.metadata.nextPageURL,
                    totalCount:
                        response.metadata.totalCount
                ),
            capability: capability
        )
    }

    private static func pipelines(
        _ pipelines: [GitLabPipeline],
        belongToProject projectID: Int
    ) -> Bool {
        pipelines.allSatisfy {
            $0.projectID == nil
                || $0.projectID == projectID
        }
    }

    private static func pipeline(
        _ pipeline: GitLabPipeline,
        matches route: GitLabPipelineRoute
    ) -> Bool {
        pipeline.id == route.pipelineID
            && (
                pipeline.projectID == nil
                    || pipeline.projectID
                        == route.projectID
            )
    }

    private static func jobs(
        _ jobs: [GitLabPipelineJob],
        match route: GitLabPipelineRoute
    ) -> Bool {
        jobs.allSatisfy {
            pipelineReference(
                $0.pipeline,
                matches: route
            )
        }
    }

    private static func triggerJobs(
        _ jobs: [GitLabPipelineTriggerJob],
        match route: GitLabPipelineRoute
    ) -> Bool {
        jobs.allSatisfy {
            pipelineReference(
                $0.pipeline,
                matches: route
            )
        }
    }

    private static func pipelineReference(
        _ pipeline: GitLabPipelineReference?,
        matches route: GitLabPipelineRoute
    ) -> Bool {
        guard let pipeline else {
            return true
        }
        return pipeline.id == route.pipelineID
            && (
                pipeline.projectID == nil
                    || pipeline.projectID
                        == route.projectID
            )
    }
}

private actor PipelineResponseValidation {
    private(set) var isValid = true

    func reject() {
        isValid = false
    }
}
