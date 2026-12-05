import Foundation

// MARK: - Status mapping

/// Maps GitHub Actions `status` + `conclusion` onto the CI status
/// vocabulary the pipeline UI already speaks (GitLab raw values).
/// Values GitHub adds later fall to "unknown" instead of failing the
/// decode.
nonisolated enum GitHubActionsStatusMapping {
    static func ciStatus(
        status: String?,
        conclusion: String?
    ) -> GitLabCIStatus {
        let status = normalized(status)
        let conclusion = normalized(conclusion)

        switch status {
        case "completed":
            return GitLabCIStatus(
                rawValue: completedStatus(conclusion)
            )
        case "in_progress":
            return GitLabCIStatus(rawValue: "running")
        case "queued", "pending":
            return GitLabCIStatus(rawValue: "pending")
        case "requested":
            return GitLabCIStatus(rawValue: "created")
        case "waiting":
            // Held by an environment protection rule or approval.
            return GitLabCIStatus(
                rawValue: "waiting_for_resource"
            )
        case "" where !conclusion.isEmpty:
            // Check-run-style payloads can carry only a conclusion.
            return GitLabCIStatus(
                rawValue: completedStatus(conclusion)
            )
        default:
            return GitLabCIStatus(rawValue: "unknown")
        }
    }

    private static func completedStatus(
        _ conclusion: String
    ) -> String {
        switch conclusion {
        case "success":
            "success"
        case "failure", "timed_out", "startup_failure":
            "failed"
        case "cancelled", "stale":
            "canceled"
        case "skipped", "neutral":
            "skipped"
        case "action_required":
            // Waits for someone to approve the run.
            "manual"
        default:
            "unknown"
        }
    }

    private static func normalized(
        _ value: String?
    ) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
    }
}

// MARK: - Run / job to pipeline models

// GitHub runs reuse the GitLab pipeline models: one run is one
// pipeline, and its jobs sit in a single synthetic stage. The models
// only expose decoding initializers, so the adapters construct them
// here (same module, extension initializers).

nonisolated extension GitLabPipelineUser {
    init(_ actor: GitHubActionsActor) {
        self.id = actor.id
        self.username = actor.login
        self.name = nil
        self.avatarURL = actor.avatarURL
        self.webURL = actor.htmlURL
    }
}

nonisolated extension GitLabPipeline {
    /// `projectID` is the numeric repository id the app uses as the
    /// project identity (`Project.id`), not a GitHub run field.
    init(
        _ run: GitHubWorkflowRun,
        projectID: Int
    ) {
        let status = GitHubActionsStatusMapping.ciStatus(
            status: run.status,
            conclusion: run.conclusion
        )
        let finishedAt: Date? =
            status.isTerminal ? run.updatedAt : nil

        self.id = run.id
        self.iid = run.runNumber.flatMap { $0 > 0 ? $0 : nil }
        self.projectID = projectID
        self.name = Self.title(for: run)
        self.sha = run.headSHA
        self.ref = Self.nonempty(run.headBranch)
            ?? String(run.headSHA.prefix(7))
        self.status = status
        self.source = Self.nonempty(run.event)
        self.createdAt = run.createdAt
        self.updatedAt = run.updatedAt
        self.startedAt = run.runStartedAt ?? run.createdAt
        self.finishedAt = finishedAt
        self.duration = Self.interval(
            from: run.runStartedAt ?? run.createdAt,
            to: finishedAt
        )
        // GitHub reports no queue time or coverage for runs.
        self.queuedDuration = nil
        self.coverage = nil
        self.archived = nil
        self.webURL = run.htmlURL
        self.user = run.actor.map(GitLabPipelineUser.init)
        self.detailedStatus = nil
    }

    /// "Workflow: Commit or PR title"; the workflow name alone when
    /// the title adds nothing (run-name equal to the workflow name).
    private static func title(
        for run: GitHubWorkflowRun
    ) -> String? {
        let workflow = nonempty(run.name)
        let title = nonempty(run.displayTitle)
        switch (workflow, title) {
        case let (workflow?, title?) where workflow != title:
            return "\(workflow): \(title)"
        case let (workflow?, _):
            return workflow
        case let (_, title?):
            return title
        default:
            return nil
        }
    }

    fileprivate static func nonempty(
        _ value: String?
    ) -> String? {
        let value = value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value?.isEmpty == false ? value : nil
    }

    fileprivate static func interval(
        from start: Date?,
        to end: Date?
    ) -> TimeInterval? {
        guard let start, let end, end >= start else {
            return nil
        }
        return end.timeIntervalSince(start)
    }
}

nonisolated extension GitLabPipelineReference {
    init?(
        runID: Int?,
        projectID: Int
    ) {
        guard let runID, runID > 0 else {
            return nil
        }
        self.id = runID
        self.projectID = projectID
        self.ref = nil
        self.sha = nil
        self.status = nil
    }
}

nonisolated extension GitLabPipelineJob {
    /// All jobs of a run share one synthetic stage because Actions
    /// has no stages and the REST API does not expose the `needs`
    /// graph.
    static let gitHubStageName = "Jobs"

    init(
        _ job: GitHubWorkflowJob,
        projectID: Int
    ) {
        let status = GitHubActionsStatusMapping.ciStatus(
            status: job.status,
            conclusion: job.conclusion
        )
        let finishedAt: Date? =
            status.isTerminal ? job.completedAt : nil

        self.id = job.id
        self.name = job.name
        self.stage = Self.gitHubStageName
        self.status = status
        self.allowFailure = false
        self.failureReason = nil
        self.createdAt = job.createdAt
        self.startedAt = job.startedAt
        self.finishedAt = finishedAt
        self.erasedAt = nil
        self.archived = nil
        self.duration = GitLabPipeline.interval(
            from: job.startedAt,
            to: finishedAt
        )
        self.queuedDuration = GitLabPipeline.interval(
            from: job.createdAt,
            to: job.startedAt
        )
        self.ref = GitLabPipeline.nonempty(job.headBranch)
        self.webURL = job.htmlURL
        self.pipeline = GitLabPipelineReference(
            runID: job.runID,
            projectID: projectID
        )
        self.user = nil
        self.runner = nil
        self.runnerManager = nil
        self.artifactSummary = GitLabPipelineArtifactSummary(
            artifacts: []
        )
    }
}

nonisolated extension GitLabJobTraceProgress {
    init(_ job: GitHubWorkflowJob) {
        self.init(
            status: GitHubActionsStatusMapping.ciStatus(
                status: job.status,
                conclusion: job.conclusion
            ),
            steps: job.steps
                .sorted { $0.number < $1.number }
                .map { step in
                    let status =
                        GitHubActionsStatusMapping.ciStatus(
                            status: step.status,
                            conclusion: step.conclusion
                        )
                    return GitLabJobTraceStep(
                        number: step.number,
                        name: step.name,
                        status: status,
                        duration: status.isTerminal
                            ? GitLabPipeline.interval(
                                from: step.startedAt,
                                to: step.completedAt
                            )
                            : nil
                    )
                }
        )
    }
}

// MARK: - Pipeline loader

/// `GitLabPipelineLoading` backed by the Actions REST API: one run
/// is one pipeline. Trigger jobs, test reports and merge-request
/// pipelines have no GitHub counterpart and answer empty / not found
/// so the existing screens degrade the way they do on old GitLab
/// instances.
nonisolated struct GitHubPipelineLoaderAdapter<
    Transport: GitLabHTTPTransport
>:
    GitLabPipelineLoading,
    Sendable
{
    private static var jobsPageSize: String { "100" }

    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>
    ) {
        self.client = client
        self.resolver = resolver
    }

    // MARK: Merge-request pipelines

    /// The workflow runs of a pull request are the runs on its head
    /// commit (`head_sha`): there is no pull request pipeline list of
    /// its own.
    @concurrent
    func loadMergeRequestPipelinesPage(
        at route: GitLabMergeRequestRoute,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipeline>
    {
        var headSHA: String?
        if nextPageURL == nil {
            let fullPath = try await resolver.resolve(
                repositoryID: route.projectID
            )
            do {
                headSHA = try await client.send(
                    GitHubRESTRequest<GitHubPullRequest>.json(
                        path: gitHubRepositoryAPIPath(fullPath)
                            + "/pulls/\(route.mergeRequestIID)"
                    )
                ).head.sha
            } catch {
                throw .github(error)
            }
        }
        // The run list lives with the overview adapter (it also feeds
        // the project's latest-run tile).
        return try await GitHubProjectOverviewAdapter(
            client: client,
            resolver: resolver
        ).runsPage(
            projectID: route.projectID,
            perPage: 30,
            after: nextPageURL,
            headSHA: headSHA
        )
    }

    func loadMergeRequestPipelinesFirstPage(
        at route: GitLabMergeRequestRoute,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabPipeline>
            ) async -> Void
    ) async throws(ProviderError) {
        await onPage(
            ResourcePageEvent(
                page: try await loadMergeRequestPipelinesPage(
                    at: route,
                    after: nil
                ),
                source: .network
            )
        )
    }

    // MARK: Run

    @concurrent
    func loadPipeline(
        at route: GitLabPipelineRoute,
        cacheLifetime: GitLabPipelineCacheLifetime,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabPipeline>
            ) async -> Void
    ) async throws(ProviderError) {
        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )

        let run: GitHubWorkflowRun
        do {
            run = try await client.send(
                GitHubRESTRequest<GitHubWorkflowRun>.json(
                    path: "repos/\(fullPath)/actions/runs/\(route.pipelineID)"
                )
            )
        } catch {
            throw .github(error)
        }

        guard run.id == route.pipelineID else {
            throw .api(.invalidResponse)
        }
        await onResponse(
            APIResponseEvent(
                value: GitLabPipeline(
                    run,
                    projectID: route.projectID
                ),
                metadata: ResponseMetadata(),
                source: .network
            )
        )
    }

    // MARK: Jobs

    @concurrent
    func loadPipelineJobsPage(
        at route: GitLabPipelineRoute,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipelineJob>
    {
        let relativePath =
            try GitHubPagination.validatedRelativePath(
                nextPageURL,
                apiBaseURL: client.apiBaseURL
            )
        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )

        let response: GitHubRawRESTResponse
        do {
            if let relativePath {
                response = try await client.sendRaw(
                    GitHubRESTRequest<GitHubWorkflowJobsResponse>
                        .json(path: relativePath)
                )
            } else {
                response = try await client.sendRaw(
                    GitHubRESTRequest<GitHubWorkflowJobsResponse>
                        .json(
                            path: "repos/\(fullPath)/actions/runs/\(route.pipelineID)/jobs",
                            query: [
                                // `latest` hides superseded re-run
                                // attempts of the same job.
                                ("filter", "latest"),
                                ("per_page", Self.jobsPageSize),
                            ]
                        )
                )
            }
        } catch {
            throw .github(error)
        }

        let decoded: GitHubWorkflowJobsResponse
        do {
            decoded = try JSONDecoder.withGitHubDates().decode(
                GitHubWorkflowJobsResponse.self,
                from: response.body
            )
        } catch {
            throw .api(.decoding)
        }

        guard
            decoded.jobs.allSatisfy({
                $0.runID == nil || $0.runID == route.pipelineID
            })
        else {
            throw .api(.invalidResponse)
        }

        return ResourcePage(
            items: Self.chronological(decoded.jobs).map {
                GitLabPipelineJob($0, projectID: route.projectID)
            },
            nextPageURL: response.nextPageURL,
            totalCount: decoded.totalCount
        )
    }

    @concurrent
    func loadPipelineJobsFirstPage(
        at route: GitLabPipelineRoute,
        cacheLifetime: GitLabPipelineCacheLifetime,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabPipelineJob>
            ) async -> Void
    ) async throws(ProviderError) {
        let page = try await loadPipelineJobsPage(
            at: route,
            after: nil
        )
        await onPage(
            ResourcePageEvent(page: page, source: .network)
        )
    }

    /// Jobs in start order: the single synthetic stage lists them
    /// the way the run executed. Jobs that have not started sort
    /// last; `id` keeps ties stable.
    private static func chronological(
        _ jobs: [GitHubWorkflowJob]
    ) -> [GitHubWorkflowJob] {
        jobs.sorted { lhs, rhs in
            switch (lhs.startedAt, rhs.startedAt) {
            case let (left?, right?) where left != right:
                left < right
            case (.some, .none):
                true
            case (.none, .some):
                false
            default:
                lhs.id < rhs.id
            }
        }
    }

    // MARK: Not served

    func loadPipelineTriggerJobsPage(
        at route: GitLabPipelineRoute,
        capability: GitLabPipelineTriggerJobsCapability,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJobsPage
    {
        GitLabPipelineTriggerJobsPage(
            page: ResourcePage(items: [], nextPageURL: nil),
            capability: capability
        )
    }

    func loadPipelineTriggerJobsFirstPage(
        at route: GitLabPipelineRoute,
        capability: GitLabPipelineTriggerJobsCapability,
        cacheLifetime: GitLabPipelineCacheLifetime,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabPipelineTriggerJob>
            ) async -> Void
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJobsCapability
    {
        await onPage(
            ResourcePageEvent(
                page: ResourcePage(items: [], nextPageURL: nil),
                source: .network
            )
        )
        return capability
    }

    func loadPipelineTestReport(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipelineTestReport
    {
        // The detail screen reads not-found as "no test report" and
        // falls back to the failed-jobs section.
        throw GitHubUnavailableService.notFound()
    }

    func loadJob(
        projectID: Int,
        jobID: Int
    ) async throws(ProviderError)
        -> GitLabPipelineJob
    {
        // Job deep links only exist for GitLab job URLs.
        throw GitHubUnavailableService.notFound()
    }
}

// MARK: - Project overview (latest run, run list)

/// Serves the project's runs list and the overview's "latest run".
/// Languages and the counters stay unavailable (rendered as "–").
nonisolated struct GitHubProjectOverviewAdapter<
    Transport: GitLabHTTPTransport
>:
    GitLabProjectOverviewLoading,
    GitLabProjectPipelineFinding,
    Sendable
{
    /// How many of the newest runs the tracking finder looks at: one
    /// push starts several workflows, and the one still running is
    /// not always the newest.
    static var finderWindow: Int { 10 }

    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>
    ) {
        self.client = client
        self.resolver = resolver
    }

    func loadLanguages(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabProjectLanguage]
    {
        throw GitHubUnavailableService.notFound()
    }

    /// Open pull requests via the search API's `total_count` (one
    /// `per_page=1` request): the list endpoint reports no total.
    @concurrent
    func loadOpenMergeRequestCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        let fullPath = try await resolver.resolve(
            repositoryID: projectID
        )
        do {
            return try await client.send(
                GitHubRESTRequest<GitHubIssueSearchTotal>.json(
                    path: "search/issues",
                    query: [
                        (
                            "q",
                            "repo:\(fullPath) type:pr state:open"
                        ),
                        ("per_page", "1"),
                    ]
                )
            ).totalCount
        } catch {
            throw .github(error)
        }
    }

    func loadBranchCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        throw GitHubUnavailableService.notFound()
    }

    /// Tag count from the tags listing: GitHub answers no total
    /// header, but the Link `rel="last"` page number × the page size
    /// (except the short tail page) gives it in one request.
    @concurrent
    func loadTagCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        let fullPath = try await resolver.resolve(
            repositoryID: projectID
        )
        let response: GitHubRawRESTResponse
        do {
            response = try await client.sendRaw(
                GitHubRESTRequest<[GitHubTag]>.json(
                    path: "repos/\(fullPath)/tags",
                    query: [("per_page", "100")]
                )
            )
        } catch {
            throw .github(error)
        }

        let decoded: [GitHubTag]
        do {
            decoded = try JSONDecoder
                .withGitHubDates()
                .decode([GitHubTag].self, from: response.body)
        } catch {
            throw .api(.decoding)
        }

        guard
            decoded.count == 100,
            let lastPage = response.lastPageNumber
        else {
            // A single (final or empty) page: the item count
            // is the whole answer.
            return decoded.count
        }
        return (lastPage - 1) * 100 + decoded.count
    }

    /// Open issues without pull requests. The repository payload's
    /// `open_issues_count` includes PRs, so the count comes from the
    /// search API's `total_count` (one `per_page=1` request).
    @concurrent
    func loadOpenIssueCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        let fullPath = try await resolver.resolve(
            repositoryID: projectID
        )
        do {
            return try await client.send(
                GitHubRESTRequest<GitHubIssueSearchTotal>.json(
                    path: "search/issues",
                    query: [
                        (
                            "q",
                            "repo:\(fullPath) type:issue state:open"
                        ),
                        ("per_page", "1"),
                    ]
                )
            ).totalCount
        } catch {
            throw .github(error)
        }
    }

    @concurrent
    func loadLatestPipeline(
        projectID: Int
    ) async throws(ProviderError)
        -> GitLabPipeline?
    {
        try await runsPage(
            projectID: projectID,
            perPage: 1,
            after: nil
        ).items.first
    }

    @concurrent
    func loadPipelinesPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipeline>
    {
        try await runsPage(
            projectID: projectID,
            perPage: 30,
            after: nextPageURL
        )
    }

    /// Newest run to follow for a subscription: the newest one still
    /// moving among the latest few, otherwise simply the newest.
    @concurrent
    func latestPipeline(
        projectID: Int,
        ref: String?
    ) async throws(ProviderError) -> GitLabPipeline? {
        let runs = try await runsPage(
            projectID: projectID,
            perPage: Self.finderWindow,
            after: nil,
            branch: ref
        ).items
        return runs.first { $0.status.isActivelyChanging }
            ?? runs.first
    }

    func runsPage(
        projectID: Int,
        perPage: Int,
        after nextPageURL: URL?,
        branch: String? = nil,
        headSHA: String? = nil
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipeline>
    {
        let relativePath =
            try GitHubPagination.validatedRelativePath(
                nextPageURL,
                apiBaseURL: client.apiBaseURL
            )
        let fullPath = try await resolver.resolve(
            repositoryID: projectID
        )

        var query: [(key: String, value: String)] = [
            ("per_page", String(perPage))
        ]
        if let branch {
            query.append(("branch", branch))
        }
        if let headSHA {
            query.append(("head_sha", headSHA))
        }

        let response: GitHubRawRESTResponse
        do {
            if let relativePath {
                response = try await client.sendRaw(
                    GitHubRESTRequest<GitHubWorkflowRunsResponse>
                        .json(path: relativePath)
                )
            } else {
                response = try await client.sendRaw(
                    GitHubRESTRequest<GitHubWorkflowRunsResponse>
                        .json(
                            path: "repos/\(fullPath)/actions/runs",
                            query: query
                        )
                )
            }
        } catch {
            throw .github(error)
        }

        let decoded: GitHubWorkflowRunsResponse
        do {
            decoded = try JSONDecoder.withGitHubDates().decode(
                GitHubWorkflowRunsResponse.self,
                from: response.body
            )
        } catch {
            throw .api(.decoding)
        }

        return ResourcePage(
            items: decoded.runs.map {
                GitLabPipeline($0, projectID: projectID)
            },
            nextPageURL: response.nextPageURL,
            totalCount: decoded.totalCount
        )
    }
}

// MARK: - Job log loader

/// Downloads a job's log (`GET …/actions/jobs/{id}/logs`) and feeds
/// the same store and indexer as GitLab traces. The endpoint answers
/// with a redirect to short-lived storage on another host: the
/// shared downloader follows it without credentials, caps the size
/// and requires https.
nonisolated struct GitHubJobTraceLoader<
    Transport: GitLabHTTPTransport,
    Downloader: GitLabHTTPFileDownloading
>:
    GitLabJobTraceLoading,
    Sendable
{
    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>
    private let downloader: Downloader
    private let store: any GitLabJobTraceImportStoring
    private let indexer: GitLabJobTraceIndexer

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>,
        downloader: Downloader,
        store: any GitLabJobTraceImportStoring,
        indexer: GitLabJobTraceIndexer = GitLabJobTraceIndexer()
    ) {
        self.client = client
        self.resolver = resolver
        self.downloader = downloader
        self.store = store
        self.indexer = indexer
    }

    func cachedDescriptor(
        for key: GitLabJobTraceKey
    ) async -> GitLabJobTraceDescriptor? {
        await store.descriptor(for: key)
    }

    var reportsProgress: Bool { true }

    /// `GET …/actions/jobs/{id}`: status plus steps. Failures read
    /// as "no progress": the next poll simply tries again.
    @concurrent
    func loadProgress(
        for key: GitLabJobTraceKey
    ) async -> GitLabJobTraceProgress? {
        guard
            let fullPath = try? await resolver.resolve(
                repositoryID: key.route.projectID
            ),
            let job = try? await client.send(
                GitHubRESTRequest<GitHubWorkflowJob>.json(
                    path:
                        "repos/\(fullPath)/actions/jobs/\(key.route.jobID)"
                )
            ),
            job.id == key.route.jobID
        else {
            return nil
        }
        return GitLabJobTraceProgress(job)
    }

    @concurrent
    func loadTrace(
        for key: GitLabJobTraceKey
    ) async throws(GitLabJobTraceLoadError)
        -> GitLabJobTraceDescriptor
    {
        let workspace: GitLabJobTraceImportWorkspace
        do {
            try Task.checkCancellation()
            workspace = try await store.beginImport(for: key)
        } catch {
            throw Self.map(error)
        }

        do {
            let fullPath = try await resolver.resolve(
                repositoryID: key.route.projectID
            )
            let request = try client.urlRequest(
                for: GitHubRESTRequest<Data>(
                    path: "repos/\(fullPath)/actions/jobs/\(key.route.jobID)/logs",
                    acceptHeader: "application/vnd.github+json"
                ) { $0 }
            )
            let downloaded = try await downloader.download(
                for: request,
                maximumByteCount:
                    GitLabJobTraceIndexer.maximumTraceByteCount,
                temporaryDirectory: workspace.directoryURL
            )
            try Task.checkCancellation()
            let normalized = try GitHubJobLogNormalizer.normalize(
                fileAt: downloaded.fileURL,
                into: workspace.directoryURL
            )
            try Task.checkCancellation()
            let prepared = try await indexer.prepare(
                traceFileURL: normalized.fileURL,
                byteCount: normalized.byteCount,
                in: workspace
            )
            try Task.checkCancellation()
            return try await store.commit(
                prepared,
                in: workspace,
                storedAt: nil
            )
        } catch {
            await store.discard(workspace)
            throw Self.map(error)
        }
    }

    private static func map(
        _ error: any Error
    ) -> GitLabJobTraceLoadError {
        switch error {
        case let error as GitLabJobTraceLoadError:
            return error
        case is CancellationError:
            return .cancelled
        case let error as ProviderError:
            return error == .api(.notFound)
                ? .noTrace
                : .session(error)
        case let error as GitHubRESTClientError:
            return .session(.github(error))
        case let error as GitLabHTTPFileDownloadError:
            return map(downloadError: error)
        case is GitLabHTTPFileRedirectError:
            return .unsafeRedirect
        case let error as GitLabJobTraceIndexingError:
            switch error {
            case .tooManyLines:
                return .tooLarge
            case .invalidFile:
                return .invalidTrace
            case .storageFailure:
                return .storage
            }
        default:
            return .storage
        }
    }

    private static func map(
        downloadError error: GitLabHTTPFileDownloadError
    ) -> GitLabJobTraceLoadError {
        switch error {
        case .responseTooLarge:
            .tooLarge
        case .incompleteResponse:
            .incomplete
        case let .unsuccessfulStatus(status):
            switch status {
            // 404/410: no such job, logs expired (retention) or the
            // signed storage link lapsed before the fetch started.
            case 404, 410:
                .noTrace
            case 401:
                .session(.api(.unauthenticated))
            case 403:
                .session(.api(.forbidden))
            case 429:
                .session(.api(.rateLimited(retryAfterSeconds: nil)))
            case 500...599:
                .session(.api(.server(statusCode: status)))
            default:
                .session(.api(.http(statusCode: status)))
            }
        case .networkFailure,
             .invalidResponse,
             .invalidConfiguration:
            .session(.api(.transport))
        case .storageFailure:
            .storage
        }
    }
}

// MARK: - Log normalization

/// GitHub prefixes every log line with an ISO-8601 timestamp (and the
/// file starts with a BOM). The web UI hides them; on a phone they eat
/// a third of the width, so the file is rewritten without them (and
/// with `##[error]` annotations as `Error:` lines) before indexing.
nonisolated enum GitHubJobLogNormalizer {
    private static let chunkByteCount = 1_024 * 1_024
    private static let newline = UInt8(ascii: "\n")

    /// Workflow annotations become plain "Error: …" lines, which the
    /// trace viewer's failure heuristics (`error:`) recognize.
    private static let annotationRewrites: [(Data, Data)] = [
        (Data("##[error]".utf8), Data("Error: ".utf8)),
        (Data("##[warning]".utf8), Data("Warning: ".utf8)),
    ]

    struct Output: Sendable {
        let fileURL: URL
        let byteCount: Int
    }

    /// Streams `source` into a new file in `directory` and deletes
    /// `source`.
    static func normalize(
        fileAt source: URL,
        into directory: URL
    ) throws -> Output {
        let target = directory.appending(
            path: ".gitmobile-normalized-" + UUID().uuidString,
            directoryHint: .notDirectory
        )
        guard
            FileManager.default.createFile(
                atPath: target.path,
                contents: nil,
                attributes: [
                    .protectionKey:
                        FileProtectionType
                        .completeUntilFirstUserAuthentication
                ]
            )
        else {
            throw GitLabHTTPFileDownloadError.storageFailure
        }

        let reader = try FileHandle(forReadingFrom: source)
        let writer = try FileHandle(forWritingTo: target)
        defer {
            try? reader.close()
            try? writer.close()
        }

        var byteCount = 0
        var carry = Data()
        var isFirstChunk = true

        func emit(_ line: Data.SubSequence, terminated: Bool) throws {
            var output = Data(line.dropFirst(prefixLength(of: line)))
            for (marker, replacement) in annotationRewrites
            where output.starts(with: marker) {
                output.replaceSubrange(
                    0..<marker.count,
                    with: replacement
                )
                break
            }
            if terminated {
                output.append(newline)
            }
            try writer.write(contentsOf: output)
            byteCount += output.count
        }

        do {
            while
                let chunk = try reader.read(upToCount: chunkByteCount),
                !chunk.isEmpty
            {
                var buffer = carry + chunk
                carry = Data()
                if isFirstChunk {
                    isFirstChunk = false
                    if buffer.starts(with: [0xEF, 0xBB, 0xBF]) {
                        buffer = buffer.dropFirst(3)
                    }
                }

                var lineStart = buffer.startIndex
                while
                    let end = buffer[lineStart...]
                        .firstIndex(of: newline)
                {
                    try emit(
                        buffer[lineStart..<end],
                        terminated: true
                    )
                    lineStart = buffer.index(after: end)
                }
                carry = Data(buffer[lineStart...])
            }
            if !carry.isEmpty {
                try emit(carry[...], terminated: false)
            }
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw GitLabHTTPFileDownloadError.storageFailure
        }

        try? FileManager.default.removeItem(at: source)
        return Output(fileURL: target, byteCount: byteCount)
    }

    /// Byte length of a leading `YYYY-MM-DDTHH:MM:SS[.fraction]Z ` (the
    /// separating space included), or 0 when the line has none.
    static func prefixLength(
        of line: Data.SubSequence
    ) -> Int {
        // Fixed part: 2026-11-21T19:18:41
        let template = Array("0000-00-00T00:00:00".utf8)
        let bytes = line.prefix(48)
        var index = bytes.startIndex
        for expected in template {
            guard index < bytes.endIndex else {
                return 0
            }
            let byte = bytes[index]
            let matches =
                expected == UInt8(ascii: "0")
                ? (UInt8(ascii: "0")...UInt8(ascii: "9"))
                    .contains(byte)
                : byte == expected
            guard matches else {
                return 0
            }
            index = bytes.index(after: index)
        }

        if
            index < bytes.endIndex,
            bytes[index] == UInt8(ascii: ".")
        {
            index = bytes.index(after: index)
            while
                index < bytes.endIndex,
                (UInt8(ascii: "0")...UInt8(ascii: "9"))
                    .contains(bytes[index])
            {
                index = bytes.index(after: index)
            }
        }

        guard
            index < bytes.endIndex,
            bytes[index] == UInt8(ascii: "Z")
        else {
            return 0
        }
        index = bytes.index(after: index)

        if
            index < bytes.endIndex,
            bytes[index] == UInt8(ascii: " ")
        {
            index = bytes.index(after: index)
        }
        return bytes.distance(from: bytes.startIndex, to: index)
    }
}
