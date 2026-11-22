import Foundation

/// `GitLabPipelineActionServing` over the Actions REST API: re-run all
/// jobs / only the failed ones, re-run one job, cancel a run. GitHub
/// answers every action with an empty `{}` (201/202), so the run or
/// job is read again afterwards and handed back for reconciliation.
/// There is no per-job cancel and no manual "play" in Actions, so those
/// actions are not in `capabilities` and the UI never offers them.
nonisolated struct GitHubPipelineActionService<
    Transport: GitLabHTTPTransport
>:
    GitLabPipelineActionServing,
    Sendable
{
    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>
    ) {
        self.client = client
        self.resolver = resolver
    }

    var capabilities: GitLabPipelineActionCapabilities {
        GitLabPipelineActionCapabilities(
            actions: [
                .retryPipeline,
                .rerunPipeline,
                .cancelPipeline,
                .retryJob,
            ],
            retriesJobsOnlyAfterPipelineFinished: true
        )
    }

    // MARK: Run actions

    /// `POST …/runs/{id}/rerun-failed-jobs`.
    @concurrent
    func retryPipeline(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError) -> GitLabPipeline {
        try await perform("rerun-failed-jobs", on: route)
    }

    /// `POST …/runs/{id}/rerun`.
    @concurrent
    func rerunPipeline(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError) -> GitLabPipeline {
        try await perform("rerun", on: route)
    }

    /// `POST …/runs/{id}/cancel`.
    @concurrent
    func cancelPipeline(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError) -> GitLabPipeline {
        try await perform("cancel", on: route)
    }

    // MARK: Job actions

    /// `POST …/jobs/{id}/rerun`. The job is read back so the screen
    /// can reconcile the row; the following refresh swaps in the new
    /// attempt.
    @concurrent
    func retryJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError) -> GitLabPipelineJob {
        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )
        let jobPath =
            "repos/\(fullPath)/actions/jobs/\(route.jobID)"

        let job: GitHubWorkflowJob
        do {
            try await client.send(
                GitHubRESTRequest<Void>.action(
                    path: jobPath + "/rerun"
                )
            )
            job = try await client.send(
                GitHubRESTRequest<GitHubWorkflowJob>.json(
                    path: jobPath
                )
            )
        } catch {
            throw .github(error)
        }

        guard
            job.id == route.jobID,
            job.runID == nil || job.runID == route.pipelineID
        else {
            throw .api(.invalidResponse)
        }
        return GitLabPipelineJob(job, projectID: route.projectID)
    }

    // MARK: Not offered by Actions

    func cancelJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError) -> GitLabPipelineJob {
        throw GitHubUnavailableService.notFound()
    }

    func playJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError) -> GitLabPipelineJob {
        throw GitHubUnavailableService.notFound()
    }

    func playTriggerJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError) -> GitLabPipelineTriggerJob {
        throw GitHubUnavailableService.notFound()
    }

    func createMergeRequestPipeline(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError) -> GitLabPipeline {
        throw GitHubUnavailableService.notFound()
    }

    // MARK: Shared

    private func perform(
        _ action: String,
        on route: GitLabPipelineRoute
    ) async throws(ProviderError) -> GitLabPipeline {
        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )
        let runPath =
            "repos/\(fullPath)/actions/runs/\(route.pipelineID)"

        let run: GitHubWorkflowRun
        do {
            try await client.send(
                GitHubRESTRequest<Void>.action(
                    path: runPath + "/" + action
                )
            )
            run = try await client.send(
                GitHubRESTRequest<GitHubWorkflowRun>.json(
                    path: runPath
                )
            )
        } catch {
            throw .github(error)
        }

        guard run.id == route.pipelineID else {
            throw .api(.invalidResponse)
        }
        return GitLabPipeline(run, projectID: route.projectID)
    }
}
