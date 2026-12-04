import Foundation
import Observation

nonisolated struct GitLabHomePipeline:
    Identifiable,
    Equatable,
    Sendable
{
    let pipeline: GitLabPipeline
    let project: GitLabHomeProject

    var id: Int { pipeline.id }
    var updatedAt: Date? {
        pipeline.updatedAt ?? pipeline.createdAt
    }

    var route: GitLabPipelineRoute? {
        GitLabPipelineRoute(
            projectID: project.id,
            pipelineID: pipeline.id
        )
    }
}

nonisolated protocol HomePipelinesLoading:
    Sendable
{
    func loadProjects() async throws(
        ProviderError
    ) -> [GitLabHomeProject]

    func loadPipelines(
        _ endpoint: GitLabAPIRequest<[GitLabPipeline]>
    ) async throws(ProviderError)
        -> [GitLabPipeline]

    /// The newest `perPage` pipelines of one project. Defaults to the
    /// GitLab endpoint; providers with another wire format override it.
    func loadPipelines(
        projectID: Int,
        perPage: Int
    ) async throws(ProviderError)
        -> [GitLabPipeline]
}

nonisolated extension HomePipelinesLoading {
    func loadPipelines(
        projectID: Int,
        perPage: Int
    ) async throws(ProviderError)
        -> [GitLabPipeline]
    {
        guard
            let endpoint = GitLabPipelineEndpoints
                .projectPipelines(
                    projectID: projectID,
                    perPage: perPage
                )
        else {
            throw .api(.invalidResponse)
        }
        return try await loadPipelines(endpoint)
    }
}

nonisolated struct LiveGitLabHomePipelinesLoader:
    HomePipelinesLoading,
    Sendable
{
    private let client:
        any GitLabSessionRequestSending

    init(
        client: any GitLabSessionRequestSending
    ) {
        self.client = client
    }

    @concurrent
    func loadProjects() async throws(
        ProviderError
    ) -> [GitLabHomeProject] {
        let endpoint: GitLabAPIRequest<
            [GitLabHomeProject]
        > = .get(
            requires: .read,
            path: ["projects"],
            query: [
                .init(
                    name: "membership",
                    value: "true"
                ),
                .init(
                    name: "order_by",
                    value: "last_activity_at"
                ),
                .init(
                    name: "sort",
                    value: "desc"
                ),
                .init(
                    name: "simple",
                    value: "true"
                ),
                .init(
                    name: "per_page",
                    value: "10"
                ),
            ]
        )
        return try await client.send(endpoint)
    }

    @concurrent
    func loadPipelines(
        _ endpoint: GitLabAPIRequest<[GitLabPipeline]>
    ) async throws(ProviderError)
        -> [GitLabPipeline]
    {
        try await client.send(endpoint)
    }
}

@MainActor
@Observable
final class HomePipelinesModel {
    enum Status: Equatable {
        case idle
        case loading
        case loaded
        case failed
    }

    private(set) var status: Status = .idle
    private(set) var pipelines:
        [GitLabHomePipeline] = []
    private(set) var loadError:
        ProviderError?

    @ObservationIgnored
    private let loader:
        any HomePipelinesLoading
    private let accountScope:
        GitLabPipelineAccountScope
    @ObservationIgnored
    private var lastLoadedAt: Date?
    @ObservationIgnored
    private let updateHub:
        GitLabPipelineUpdateHub
    @ObservationIgnored
    private var updateSubscription:
        PipelineUpdateSubscription?
    /// Account identity for the pipeline-update channel: entries from
    /// another account never reach this module.
    @ObservationIgnored
    private let updateAccountID: AccountID?

    private nonisolated static let projectLimit =
        10
    private nonisolated static let
        maxConcurrentProjects = 4
    private nonisolated static let
        perProjectPipelineCount = 3

    init(
        loader: any HomePipelinesLoading,
        accountID: AccountID?,
        pipelineUpdates:
            GitLabPipelineUpdateHub = .shared,
        isAccountCurrent:
            @escaping @MainActor () -> Bool
    ) {
        self.loader = loader
        self.updateAccountID = accountID
        updateHub = pipelineUpdates
        accountScope = GitLabPipelineAccountScope(
            isCurrent: isAccountCurrent
        )
    }

    var activePipelines: [GitLabHomePipeline] {
        pipelines.filter {
            $0.pipeline.status.isActivelyChanging
        }
    }

    var failedPipelines: [GitLabHomePipeline] {
        pipelines.filter {
            $0.pipeline.status.rawValue == "failed"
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

    var loaderDescription:
        any HomePipelinesLoading {
        loader
    }

    /// Starts push-row updates for the module's account: a detail
    /// screen retry, cancel or poll of a Home pipeline updates the
    /// matching row in place, without reloading the module's
    /// projects. Safe to call on every appearance; subscribes once.
    func observePipelineUpdates() {
        guard
            updateSubscription == nil,
            let accountID = updateAccountID
        else {
            return
        }
        updateSubscription = updateHub.updates(
            accountID: accountID
        ) { [weak self] pipeline in
            self?.reconcileUpdate(pipeline)
        }
    }

    private func reconcileUpdate(
        _ pipeline: GitLabPipeline
    ) {
        guard
            accountScope.check(),
            let index = pipelines.firstIndex(
                where: {
                    $0.pipeline.id == pipeline.id
                        && ($0.pipeline.projectID == nil
                            || pipeline.projectID == nil
                            || $0.pipeline.projectID
                                == pipeline.projectID)
                }
            )
        else {
            return
        }
        pipelines[index] = GitLabHomePipeline(
            pipeline: pipeline,
            project: pipelines[index].project
        )
    }

    func loadIfNeeded() async {
        // A loaded-but-stale module (the screen was away, a pipeline
        // restarted meanwhile) reloads instead of waiting for a pull
        // gesture; the screen-policy TTL decides, not a cache age.
        if
            status == .loaded,
            !isLoading,
            PipelineScreenPolicy.isStale(
                since: lastLoadedAt,
                now: Date()
            )
        {
            status = .idle
        }
        guard status == .idle else {
            return
        }
        await load()
    }

    func refresh() async {
        await load()
    }

    private var isLoading: Bool {
        status == .loading
    }

    private func load() async {
        guard accountScope.check() else {
            return
        }

        // A load cancelled mid-flight (the Home screen left the
        // screen, e.g. a widget link opened a pipeline) must not leave
        // `.loading` behind: `loadIfNeeded` only runs from `.idle`.
        let previousStatus = status == .loading ? .idle : status
        status = .loading
        loadError = nil

        do {
            let projects = try await loader
                .loadProjects()
            let candidates = projects
                .filter {
                    GitLabPipelineEndpoints
                        .projectPipelines(
                            projectID: $0.id,
                            perPage: Self
                                .perProjectPipelineCount
                        ) != nil
                }
                .prefix(Self.projectLimit)

            let collected = try await Self.load(
                candidates: Array(candidates),
                loader: loader,
                accountScope: accountScope
            )

            guard accountScope.check() else {
                status = previousStatus
                return
            }

            pipelines = collected
                .sorted { lhs, rhs in
                    let lhsTime =
                        lhs.updatedAt
                        ?? .distantPast
                    let rhsTime =
                        rhs.updatedAt
                        ?? .distantPast
                    if lhsTime != rhsTime {
                        return lhsTime > rhsTime
                    }
                    return lhs.id > rhs.id
                }
            status = .loaded
            lastLoadedAt = Date()
        } catch {
            guard
                accountScope.check(),
                !Task.isCancelled
            else {
                status = previousStatus
                return
            }
            loadError =
                error as? ProviderError
                ?? .api(.invalidResponse)
            status = .failed
        }
    }

    private nonisolated static func load(
        candidates: [GitLabHomeProject],
        loader: any HomePipelinesLoading,
        accountScope: GitLabPipelineAccountScope
    ) async throws -> [GitLabHomePipeline] {
        try await withThrowingTaskGroup(
            of: [GitLabHomePipeline].self,
            body: { (group: inout ThrowingTaskGroup<
                [GitLabHomePipeline],
                any Error
            >) -> [GitLabHomePipeline] in
            var nextIndex =
                candidates.startIndex
            var inFlight = 0
            var results:
                [GitLabHomePipeline] = []
            let maxConcurrent =
                HomePipelinesModel
                .maxConcurrentProjects
            let perProjectCount =
                HomePipelinesModel
                .perProjectPipelineCount

            func fill() {
                while inFlight < maxConcurrent,
                    nextIndex
                        < candidates.endIndex
                {
                    let project =
                        candidates[nextIndex]
                    guard
                        GitLabPipelineEndpoints
                            .projectPipelines(
                                projectID:
                                    project.id,
                                perPage:
                                    perProjectCount
                            ) != nil
                    else {
                        nextIndex += 1
                        continue
                    }
                    inFlight += 1
                    nextIndex += 1
                    group.addTask {
                        guard
                            await accountScope
                            .check()
                        else {
                            throw
                                ProviderError
                                .api(
                                    .cancelled
                                )
                        }
                        let fetched =
                            try await loader
                            .loadPipelines(
                                projectID:
                                    project.id,
                                perPage:
                                    perProjectCount
                            )
                        return fetched
                            .filter {
                                $0.projectID
                                    == nil
                                    || $0
                                    .projectID
                                    == project
                                    .id
                            }
                            .map {
                                GitLabHomePipeline(
                                    pipeline: $0,
                                    project:
                                        project
                                )
                            }
                    }
                }
            }

            fill()
            for try await fetched in group {
                inFlight -= 1
                results.append(
                    contentsOf: fetched
                )
                fill()
            }
            return results
        })
    }
}
