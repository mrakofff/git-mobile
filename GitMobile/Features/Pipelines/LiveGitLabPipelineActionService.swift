import Foundation

nonisolated protocol PipelineActionServing:
    Sendable
{
    func retryPipeline(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipeline

    func cancelPipeline(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipeline

    func retryJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineJob

    func cancelJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineJob

    func playJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineJob

    func playTriggerJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJob

    func createMergeRequestPipeline(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabPipeline

    /// Re-runs every job of a finished pipeline, not only the failed
    /// ones. Only providers whose capabilities include
    /// `.rerunPipeline` implement it.
    func rerunPipeline(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipeline

    var capabilities: GitLabPipelineActionCapabilities { get }
}

nonisolated extension PipelineActionServing {
    func rerunPipeline(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipeline
    {
        throw .api(.notFound)
    }

    var capabilities: GitLabPipelineActionCapabilities {
        .gitLab
    }
}

nonisolated struct
    LiveGitLabPipelineActionService:
    PipelineActionServing,
    Sendable
{
    private let client:
        any GitLabSessionRequestSending

    init(
        client:
            any GitLabSessionRequestSending
    ) {
        self.client = client
    }

    @concurrent
    func retryPipeline(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipeline
    {
        try await sendPipelineMutation(
            GitLabPipelineEndpoints
                .retryPipeline(at: route),
            route: route
        )
    }

    @concurrent
    func cancelPipeline(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipeline
    {
        try await sendPipelineMutation(
            GitLabPipelineEndpoints
                .cancelPipeline(at: route),
            route: route
        )
    }

    @concurrent
    func retryJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineJob
    {
        try await sendJobMutation(
            GitLabPipelineEndpoints
                .retryJob(at: route),
            route: route,
            requiresSameJobID: false
        )
    }

    @concurrent
    func cancelJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineJob
    {
        try await sendJobMutation(
            GitLabPipelineEndpoints
                .cancelJob(at: route),
            route: route,
            requiresSameJobID: true
        )
    }

    @concurrent
    func playJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineJob
    {
        try await sendJobMutation(
            GitLabPipelineEndpoints
                .playJob(at: route),
            route: route,
            requiresSameJobID: true
        )
    }

    @concurrent
    func playTriggerJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJob
    {
        try await sendTriggerJobMutation(
            GitLabPipelineEndpoints
                .playTriggerJob(at: route),
            route: route
        )
    }

    @concurrent
    func createMergeRequestPipeline(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabPipeline
    {
        guard
            let endpoint =
                GitLabPipelineEndpoints
                .createMergeRequestPipeline(
                    at: route
                )
        else {
            throw .api(.invalidResponse)
        }

        return try await sendMutation(
            endpoint,
            validates: {
                $0.projectID == nil
                    || $0.projectID
                        == route.projectID
            },
            invalidate: {
                await invalidateMergeRequestPipelines(
                    at: route
                )
            }
        )
    }
}

private nonisolated extension
    LiveGitLabPipelineActionService
{
    @concurrent
    func sendPipelineMutation(
        _ endpoint:
            GitLabAPIRequest<
                GitLabPipeline
            >,
        route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipeline
    {
        try await sendMutation(
            endpoint,
            validates: {
                $0.id == route.pipelineID
                    && (
                        $0.projectID == nil
                            || $0.projectID
                                == route.projectID
                    )
            },
            invalidate: {
                await invalidatePipelineReads(
                    at: route
                )
            }
        )
    }

    @concurrent
    func sendJobMutation(
        _ endpoint:
            GitLabAPIRequest<
                GitLabPipelineJob
            >,
        route: GitLabJobRoute,
        requiresSameJobID: Bool
    ) async throws(ProviderError)
        -> GitLabPipelineJob
    {
        try await sendMutation(
            endpoint,
            validates: { job in
                (
                    !requiresSameJobID
                        || job.id == route.jobID
                )
                    && Self.job(
                        job,
                        matches: route
                    )
            },
            invalidate: {
                await invalidateJobReads(
                    at: route.pipelineRoute
                )
            }
        )
    }

    @concurrent
    func sendTriggerJobMutation(
        _ endpoint:
            GitLabAPIRequest<
                GitLabPipelineTriggerJob
            >,
        route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJob
    {
        try await sendMutation(
            endpoint,
            validates: {
                $0.id == route.jobID
                    && Self.triggerJob(
                        $0,
                        matches: route
                    )
            },
            invalidate: {
                await invalidateTriggerJobReads(
                    at: route.pipelineRoute
                )
            }
        )
    }

    @concurrent
    func sendMutation<Response>(
        _ endpoint:
            GitLabAPIRequest<Response>,
        validates:
            @escaping @Sendable (
                Response
            ) -> Bool,
        invalidate:
            @escaping @Sendable () async -> Void
    ) async throws(ProviderError)
        -> Response
    {
        do {
            let response =
                try await client.send(
                    endpoint
                )
            guard validates(response) else {
                throw ProviderError
                    .api(.invalidResponse)
            }
            await invalidate()
            return response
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
                await invalidate()
            }
            throw sessionError
        }
    }

    @concurrent
    func invalidatePipelineReads(
        at route: GitLabPipelineRoute
    ) async {
        await client.invalidateCachedResponse(
            GitLabPipelineEndpoints
                .pipeline(at: route)
        )
        await client.invalidateCachedResponse(
            GitLabPipelineEndpoints
                .jobs(at: route)
        )
        await client.invalidateCachedResponse(
            GitLabPipelineEndpoints
                .triggerJobs(at: route)
        )
        await client.invalidateCachedResponse(
            GitLabPipelineEndpoints
                .legacyTriggerJobs(at: route)
        )
    }

    @concurrent
    func invalidateJobReads(
        at route: GitLabPipelineRoute
    ) async {
        await client.invalidateCachedResponse(
            GitLabPipelineEndpoints
                .pipeline(at: route)
        )
        await client.invalidateCachedResponse(
            GitLabPipelineEndpoints
                .jobs(at: route)
        )
    }

    @concurrent
    func invalidateTriggerJobReads(
        at route: GitLabPipelineRoute
    ) async {
        await client.invalidateCachedResponse(
            GitLabPipelineEndpoints
                .pipeline(at: route)
        )
        await client.invalidateCachedResponse(
            GitLabPipelineEndpoints
                .triggerJobs(at: route)
        )
        await client.invalidateCachedResponse(
            GitLabPipelineEndpoints
                .legacyTriggerJobs(at: route)
        )
    }

    @concurrent
    func invalidateMergeRequestPipelines(
        at route: GitLabMergeRequestRoute
    ) async {
        guard
            let endpoint =
                GitLabPipelineEndpoints
                .mergeRequestPipelines(
                    at: route
                )
        else {
            return
        }
        await client.invalidateCachedResponse(
            endpoint
        )
    }

    static func job(
        _ job: GitLabPipelineJob,
        matches route: GitLabJobRoute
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

    static func triggerJob(
        _ job: GitLabPipelineTriggerJob,
        matches route: GitLabJobRoute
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
}
