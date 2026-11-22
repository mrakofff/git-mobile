import Foundation
import Synchronization
import Testing

@testable import GitMobile

// MARK: - Support

private enum ActionSupport {
    static let projectID = 12_888_993
    static let runID = GitHubActionsFixtures.failedRunID
    static let jobID = GitHubActionsFixtures.failedRunJobID
    static let runPath =
        "/repos/home-assistant/core/actions/runs/\(runID)"
    static let jobPath =
        "/repos/home-assistant/core/actions/jobs/\(jobID)"

    static func service(
        _ transport: GitHubRoutingTransport
    ) -> GitHubPipelineActionService<GitHubRoutingTransport> {
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport
        )
        let resolver = GitHubRepositoryPathResolver(client: client)
        resolver.remember(
            repositoryID: projectID,
            fullPath: "home-assistant/core"
        )
        return GitHubPipelineActionService(
            client: client,
            resolver: resolver
        )
    }

    static func runBody(
        id: Int = runID,
        status: String,
        conclusion: String? = nil
    ) throws -> Data {
        var object: [String: Any] = [
            "id": id,
            "head_sha": "5fcbf6404301911d504d96614bc8f6eaedb31d98",
            "status": status,
            "name": "CI",
        ]
        object["conclusion"] = conclusion
        return try JSONSerialization.data(withJSONObject: object)
    }

    /// The captured failed job, as the single-job endpoint returns it.
    static func jobBody(
        status: String? = nil,
        runID: Int? = nil
    ) throws -> Data {
        let page = try #require(
            JSONSerialization.jsonObject(
                with: Data(
                    GitHubActionsFixtures.failedRunJobsJSON.utf8
                )
            ) as? [String: Any]
        )
        let jobs = try #require(page["jobs"] as? [[String: Any]])
        var job = try #require(
            jobs.first { $0["id"] as? Int == jobID }
        )
        if let status {
            job["status"] = status
            job["conclusion"] = nil
        }
        if let runID {
            job["run_id"] = runID
        }
        return try JSONSerialization.data(withJSONObject: job)
    }

    static func route() throws -> GitLabPipelineRoute {
        try #require(
            GitLabPipelineRoute(
                projectID: projectID,
                pipelineID: runID
            )
        )
    }

    static func jobRoute() throws -> GitLabJobRoute {
        try #require(
            GitLabJobRoute(
                projectID: projectID,
                pipelineID: runID,
                jobID: jobID
            )
        )
    }

    static func summary(
        of requests: [URLRequest]
    ) -> [String] {
        requests.map {
            ($0.httpMethod ?? "?") + " " + ($0.url?.path ?? "")
        }
    }
}

// MARK: - Client

@Suite("GitHub action requests")
struct GitHubActionRequestTests {
    @Test("An action is a bodyless POST that accepts an empty 201")
    func buildsBodylessPost() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                ActionSupport.runPath + "/rerun":
                    .init(body: Data("{}".utf8), statusCode: 201)
            ]
        )
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport
        )

        try await client.send(
            GitHubRESTRequest<Void>.action(
                path: "repos/home-assistant/core/actions/runs/"
                    + "\(ActionSupport.runID)/rerun"
            )
        )

        let request = try #require(transport.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.httpBody == nil)
        #expect(
            request.value(forHTTPHeaderField: "Authorization")
                == "Bearer pat-secret"
        )
        #expect(
            request.value(forHTTPHeaderField: "Accept")
                == "application/vnd.github+json"
        )
    }

    @Test("409 and 422 are rejections, other 4xx/5xx keep their class")
    func mapsStatuses() {
        #expect(
            ProviderError.github(.http(statusCode: 409))
                == .api(.validation(statusCode: 409))
        )
        #expect(
            ProviderError.github(.http(statusCode: 422))
                == .api(.validation(statusCode: 422))
        )
        #expect(
            ProviderError.github(.http(statusCode: 503))
                == .api(.server(statusCode: 503))
        )
        #expect(
            ProviderError.github(.forbidden) == .api(.forbidden)
        )
        // A refusal means nothing was applied; a 5xx may have been.
        #expect(
            ProviderError.github(.http(statusCode: 409))
                .mutationDeliveryCertainty == .rejected
        )
        #expect(
            ProviderError.github(.http(statusCode: 503))
                .mutationDeliveryCertainty == .deliveryUnknown
        )
    }
}

// MARK: - Service

@Suite("GitHub pipeline action service")
struct GitHubPipelineActionServiceTests {
    @Test(
        "Each run action posts to its endpoint, then reads the run back",
        arguments: [
            ("retry", "rerun-failed-jobs"),
            ("rerun", "rerun"),
            ("cancel", "cancel"),
        ]
    )
    func runActions(kind: String, endpoint: String) async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                ActionSupport.runPath + "/" + endpoint:
                    .init(body: Data("{}".utf8), statusCode: 201),
                ActionSupport.runPath:
                    .init(
                        body: try ActionSupport.runBody(
                            status: "queued"
                        )
                    ),
            ]
        )
        let service = ActionSupport.service(transport)
        let route = try ActionSupport.route()

        let pipeline: GitLabPipeline =
            switch kind {
            case "retry":
                try await service.retryPipeline(at: route)
            case "rerun":
                try await service.rerunPipeline(at: route)
            default:
                try await service.cancelPipeline(at: route)
            }

        #expect(
            ActionSupport.summary(of: transport.requests) == [
                "POST " + ActionSupport.runPath + "/" + endpoint,
                "GET " + ActionSupport.runPath,
            ]
        )
        #expect(pipeline.id == ActionSupport.runID)
        #expect(pipeline.projectID == ActionSupport.projectID)
        #expect(pipeline.status.rawValue == "pending")
    }

    @Test("A job re-run posts to the job and returns it read back")
    func retriesJob() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                ActionSupport.jobPath + "/rerun":
                    .init(body: Data("{}".utf8), statusCode: 201),
                ActionSupport.jobPath:
                    .init(
                        body: try ActionSupport.jobBody(
                            status: "queued"
                        )
                    ),
            ]
        )
        let service = ActionSupport.service(transport)

        let job = try await service.retryJob(
            at: try ActionSupport.jobRoute()
        )

        #expect(
            ActionSupport.summary(of: transport.requests) == [
                "POST " + ActionSupport.jobPath + "/rerun",
                "GET " + ActionSupport.jobPath,
            ]
        )
        #expect(job.id == ActionSupport.jobID)
        #expect(job.status.rawValue == "pending")
        #expect(job.pipeline?.id == ActionSupport.runID)
    }

    @Test("Answers about another run or job are not trusted")
    func rejectsForeignReadBack() async throws {
        let foreignRun = GitHubRoutingTransport(
            routes: [
                ActionSupport.runPath + "/rerun":
                    .init(body: Data("{}".utf8), statusCode: 201),
                ActionSupport.runPath:
                    .init(
                        body: try ActionSupport.runBody(
                            id: 7,
                            status: "queued"
                        )
                    ),
            ]
        )
        await #expect(throws: ProviderError.api(.invalidResponse)) {
            try await ActionSupport.service(foreignRun)
                .rerunPipeline(at: try ActionSupport.route())
        }

        let foreignJob = GitHubRoutingTransport(
            routes: [
                ActionSupport.jobPath + "/rerun":
                    .init(body: Data("{}".utf8), statusCode: 201),
                ActionSupport.jobPath:
                    .init(
                        body: try ActionSupport.jobBody(runID: 99)
                    ),
            ]
        )
        await #expect(throws: ProviderError.api(.invalidResponse)) {
            try await ActionSupport.service(foreignJob)
                .retryJob(at: try ActionSupport.jobRoute())
        }
    }

    @Test(
        "A refused action surfaces its class and skips the read-back",
        arguments: [
            (403, ProviderError.api(.forbidden)),
            (404, ProviderError.api(.notFound)),
            (409, ProviderError.api(.validation(statusCode: 409))),
            (422, ProviderError.api(.validation(statusCode: 422))),
        ]
    )
    func refusals(
        status: Int,
        expected: ProviderError
    ) async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                ActionSupport.runPath + "/cancel":
                    .init(
                        body: Data(#"{"message":"No"}"#.utf8),
                        statusCode: status
                    )
            ]
        )

        await #expect(throws: expected) {
            try await ActionSupport.service(transport)
                .cancelPipeline(at: try ActionSupport.route())
        }
        #expect(transport.requests.count == 1)
    }

    @Test("Capabilities leave out job cancel/play and gate job retry")
    func capabilities() {
        let capabilities = ActionSupport.service(
            GitHubRoutingTransport(routes: [:])
        ).capabilities

        #expect(
            capabilities.actions == [
                .retryPipeline, .rerunPipeline, .cancelPipeline,
                .retryJob,
            ]
        )
        #expect(capabilities.retriesJobsOnlyAfterPipelineFinished)
        #expect(
            GitLabPipelineActionCapabilities.gitLab.actions
                .contains(.rerunPipeline) == false
        )
    }

    @Test("The GitHub manifest serves pipeline actions")
    func manifest() {
        #expect(GitHubProvider.manifest.supports(.pipelineActions))
    }
}

// MARK: - Action model with GitHub capabilities

@Suite("GitHub pipeline actions in the action model")
@MainActor
struct GitHubPipelineActionModelTests {
    private func pipeline(
        _ status: String
    ) throws -> GitLabPipeline {
        try JSONDecoder().decode(
            GitLabPipeline.self,
            from: Data(
                """
                {"id": \(ActionSupport.runID),
                 "project_id": \(ActionSupport.projectID),
                 "sha": "abc", "ref": "dev", "status": "\(status)"}
                """.utf8
            )
        )
    }

    private func job(_ status: String) throws -> GitLabPipelineJob {
        try JSONDecoder().decode(
            GitLabPipelineJob.self,
            from: Data(
                """
                {"id": \(ActionSupport.jobID), "name": "Run prek",
                 "stage": "Jobs", "status": "\(status)"}
                """.utf8
            )
        )
    }

    private final class State {
        var pipeline: GitLabPipeline
        var reconciled: [GitLabPipeline] = []
        var refreshCount = 0

        init(pipeline: GitLabPipeline) {
            self.pipeline = pipeline
        }
    }

    private func model(
        state: State,
        jobs: [GitLabPipelineJob],
        service: any GitLabPipelineActionServing
    ) throws -> GitLabPipelineActionModel {
        GitLabPipelineActionModel(
            accountID: GitLabAccountID(
                host: try GitLabHost("github.com"),
                userID: 1
            ),
            route: try ActionSupport.route(),
            apiAccess: .readWrite,
            capabilities: service.capabilities,
            service: service,
            traceStore: RecordingGitLabJobTraceStore(),
            isAccountCurrent: { true },
            currentPipeline: { state.pipeline },
            currentJobs: { jobs },
            currentTriggerJobs: { [] },
            reconcilePipeline: {
                state.pipeline = $0
                state.reconciled.append($0)
            },
            reconcileJob: { _ in },
            reconcileTriggerJob: { _ in },
            refresh: { state.refreshCount += 1 }
        )
    }

    private func githubService(
        _ transport: GitHubRoutingTransport = .init(routes: [:])
    ) -> GitHubPipelineActionService<GitHubRoutingTransport> {
        ActionSupport.service(transport)
    }

    @Test("Offers retry-failed and re-run-all on a failed run, re-run alone on others")
    func runActionsByStatus() throws {
        let state = State(pipeline: try pipeline("failed"))
        let model = try model(
            state: state,
            jobs: [],
            service: githubService()
        )

        #expect(
            model.availablePipelineActions
                == [.retryPipeline, .rerunPipeline]
        )
        state.pipeline = try pipeline("success")
        #expect(model.availablePipelineActions == [.rerunPipeline])
        state.pipeline = try pipeline("canceled")
        #expect(model.availablePipelineActions == [.rerunPipeline])
        state.pipeline = try pipeline("running")
        #expect(model.availablePipelineActions == [.cancelPipeline])
        state.pipeline = try pipeline("skipped")
        #expect(model.availablePipelineActions.isEmpty)
    }

    @Test("GitLab capabilities keep their single retry and no re-run-all")
    func gitLabUnchanged() throws {
        let state = State(pipeline: try pipeline("failed"))
        let model = try model(
            state: state,
            jobs: [],
            service: UnavailableGitLabPipelineActionService()
        )

        #expect(model.availablePipelineActions == [.retryPipeline])
        state.pipeline = try pipeline("success")
        #expect(model.availablePipelineActions.isEmpty)
        state.pipeline = try pipeline("canceled")
        #expect(model.availablePipelineActions == [.retryPipeline])
    }

    @Test("A job retry needs a finished run; cancel and play are never offered")
    func jobActions() throws {
        let failedJob = try job("failed")
        let state = State(pipeline: try pipeline("running"))
        let model = try model(
            state: state,
            jobs: [failedJob],
            service: githubService()
        )

        #expect(model.availableJobActions(for: failedJob).isEmpty)

        state.pipeline = try pipeline("failed")
        #expect(
            model.availableJobActions(for: failedJob) == [.retryJob]
        )
        #expect(
            model.availableJobActions(for: try job("running")).isEmpty
        )
        #expect(
            model.availableJobActions(for: try job("manual")).isEmpty
        )
        #expect(
            model.availableJobActions(for: try job("pending")).isEmpty
        )
    }

    @Test("Confirming a re-run posts, reconciles the read-back run and refreshes")
    func rerunsThroughModel() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                ActionSupport.runPath + "/rerun":
                    .init(body: Data("{}".utf8), statusCode: 201),
                ActionSupport.runPath:
                    .init(
                        body: try ActionSupport.runBody(
                            status: "queued"
                        )
                    ),
            ]
        )
        let state = State(pipeline: try pipeline("success"))
        let model = try model(
            state: state,
            jobs: [],
            service: githubService(transport)
        )

        model.request(.rerunPipeline)
        #expect(model.confirmation?.action == .rerunPipeline)
        #expect(
            model.confirmation?.message.contains("Re-run all jobs")
                == true
        )
        await model.confirm()

        #expect(model.failure == nil)
        #expect(state.pipeline.status.rawValue == "pending")
        #expect(state.refreshCount == 1)
        #expect(
            ActionSupport.summary(of: transport.requests).first
                == "POST " + ActionSupport.runPath + "/rerun"
        )
    }

    @Test("A refused cancel keeps the typed error for the alert")
    func refusedCancel() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                ActionSupport.runPath + "/cancel":
                    .init(body: Data("{}".utf8), statusCode: 409)
            ]
        )
        let state = State(pipeline: try pipeline("running"))
        let model = try model(
            state: state,
            jobs: [],
            service: githubService(transport)
        )

        model.request(.cancelPipeline)
        await model.confirm()

        #expect(
            model.failure
                == .mutation(
                    .api(.validation(statusCode: 409)),
                    .rejected
                )
        )
        #expect(state.refreshCount == 1)
    }
}
