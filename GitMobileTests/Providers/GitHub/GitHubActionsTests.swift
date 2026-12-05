import Foundation
import Synchronization
import Testing

@testable import GitMobile

// MARK: - Support

/// Serves canned responses by request path and records every request.
nonisolated final class GitHubRoutingTransport:
    GitLabHTTPTransport,
    Sendable
{
    struct Reply: Sendable {
        var body: Data
        var statusCode = 200
        var headers: [String: String] = [:]
    }

    private let routes: Mutex<[String: Reply]>
    private let recorded = Mutex<[URLRequest]>([])

    /// Keys are `path?query` (query omitted when empty).
    init(routes: [String: Reply]) {
        self.routes = Mutex(routes)
    }

    var requests: [URLRequest] {
        recorded.withLock { $0 }
    }

    func data(
        for request: URLRequest
    ) async throws -> (Data, URLResponse) {
        recorded.withLock { $0.append(request) }
        let url = try #require(request.url)
        var key = url.path
        if let query = url.query {
            key += "?" + query
        }
        guard let reply = routes.withLock({ $0[key] }) else {
            return (
                Data(#"{"message":"Not Found"}"#.utf8),
                try #require(
                    HTTPURLResponse(
                        url: url,
                        statusCode: 404,
                        httpVersion: "HTTP/2",
                        headerFields: nil
                    )
                )
            )
        }
        return (
            reply.body,
            try #require(
                HTTPURLResponse(
                    url: url,
                    statusCode: reply.statusCode,
                    httpVersion: "HTTP/2",
                    headerFields: reply.headers
                )
            )
        )
    }
}

private enum Support {
    static let projectID = 12_888_993
    static let fullPath = "home-assistant/core"

    static func makeAdapters(
        _ transport: GitHubRoutingTransport
    ) -> (
        pipelines: GitHubPipelineLoaderAdapter<GitHubRoutingTransport>,
        overview: GitHubProjectOverviewAdapter<GitHubRoutingTransport>,
        client: GitHubRESTClient<GitHubRoutingTransport>,
        resolver: GitHubRepositoryPathResolver<GitHubRoutingTransport>
    ) {
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport
        )
        let resolver = GitHubRepositoryPathResolver(client: client)
        resolver.remember(
            repositoryID: projectID,
            fullPath: fullPath
        )
        return (
            GitHubPipelineLoaderAdapter(
                client: client,
                resolver: resolver
            ),
            GitHubProjectOverviewAdapter(
                client: client,
                resolver: resolver
            ),
            client,
            resolver
        )
    }

    static func decodeRuns() throws -> GitHubWorkflowRunsResponse {
        try JSONDecoder.withGitHubDates().decode(
            GitHubWorkflowRunsResponse.self,
            from: Data(GitHubActionsFixtures.runsPageJSON.utf8)
        )
    }

    static func decodeJobs() throws -> GitHubWorkflowJobsResponse {
        try JSONDecoder.withGitHubDates().decode(
            GitHubWorkflowJobsResponse.self,
            from: Data(GitHubActionsFixtures.failedRunJobsJSON.utf8)
        )
    }

    static func route(
        projectID: Int = Support.projectID,
        pipelineID: Int
    ) throws -> GitLabPipelineRoute {
        try #require(
            GitLabPipelineRoute(
                projectID: projectID,
                pipelineID: pipelineID
            )
        )
    }
}

// MARK: - Status mapping

@Suite("GitHub Actions status mapping")
struct GitHubActionsStatusMappingTests {
    @Test(
        "Maps status and conclusion onto the CI vocabulary",
        arguments: [
            ("queued", nil, "pending"),
            ("pending", nil, "pending"),
            ("requested", nil, "created"),
            ("waiting", nil, "waiting_for_resource"),
            ("in_progress", nil, "running"),
            ("completed", "success", "success"),
            ("completed", "failure", "failed"),
            ("completed", "timed_out", "failed"),
            ("completed", "startup_failure", "failed"),
            ("completed", "cancelled", "canceled"),
            ("completed", "stale", "canceled"),
            ("completed", "skipped", "skipped"),
            ("completed", "neutral", "skipped"),
            ("completed", "action_required", "manual"),
            // Open sets: new values must not crash the page.
            ("completed", "something_new", "unknown"),
            ("completed", nil, "unknown"),
            ("brand_new_status", nil, "unknown"),
            (nil, nil, "unknown"),
            // Odd casing and whitespace are normalized.
            (" In_Progress ", nil, "running"),
            ("COMPLETED", "Failure", "failed"),
            // A conclusion without status (check-run style).
            (nil, "success", "success"),
        ] as [(String?, String?, String)]
    )
    func mapsStatuses(
        status: String?,
        conclusion: String?,
        expected: String
    ) {
        #expect(
            GitHubActionsStatusMapping.ciStatus(
                status: status,
                conclusion: conclusion
            ).rawValue == expected
        )
    }

    @Test("Mapped statuses read sensibly in the existing UI vocabulary")
    func titles() {
        let failed = GitHubActionsStatusMapping.ciStatus(
            status: "completed",
            conclusion: "timed_out"
        )
        #expect(failed.title == "Failed")
        #expect(failed.isTerminal)

        let running = GitHubActionsStatusMapping.ciStatus(
            status: "in_progress",
            conclusion: nil
        )
        #expect(running.title == "Running")
        #expect(running.isActivelyChanging)

        let unknown = GitHubActionsStatusMapping.ciStatus(
            status: "nope",
            conclusion: nil
        )
        #expect(unknown.title == "Unknown")
        #expect(!unknown.isTerminal)
    }
}

// MARK: - Wire models and adapters

@Suite("GitHub Actions run and job adapters")
struct GitHubActionsAdapterTests {
    @Test("Decodes the captured runs page, including unknown fields")
    func decodesRunsPage() throws {
        let page = try Support.decodeRuns()

        #expect(page.totalCount == 2500)
        #expect(page.runs.count == 7)
        #expect(
            page.runs.map(\.status) == [
                "completed", "completed", "completed", "completed",
                "completed", "in_progress", "queued",
            ]
        )
        #expect(
            page.runs.map(\.conclusion) == [
                "failure", "success", "cancelled", "skipped",
                "action_required", nil, nil,
            ]
        )
        let failed = try #require(page.runs.first)
        #expect(failed.id == GitHubActionsFixtures.failedRunID)
        #expect(failed.runNumber == 393_573)
        #expect(failed.actor?.login == "baylanger")
        #expect(failed.repositoryID == Support.projectID)
    }

    @Test("A run with an unknown status and missing optionals still decodes")
    func toleratesSparseRun() throws {
        let json = """
        {"total_count":1,"workflow_runs":[
        {"id":7,"head_sha":"abc","status":"teleporting","new_field":{"x":1},
         "created_at":"not-a-date","run_number":"oops"}
        ]}
        """
        let page = try JSONDecoder.withGitHubDates().decode(
            GitHubWorkflowRunsResponse.self,
            from: Data(json.utf8)
        )
        let run = try #require(page.runs.first)
        #expect(run.createdAt == nil)
        #expect(run.runNumber == nil)

        let pipeline = GitLabPipeline(run, projectID: 5)
        #expect(pipeline.status.title == "Unknown")
        #expect(pipeline.name == nil)
        #expect(pipeline.ref == "abc")
        #expect(pipeline.iid == nil)
    }

    @Test("Maps a failed run onto a pipeline")
    func mapsFailedRun() throws {
        let page = try Support.decodeRuns()
        let pipeline = GitLabPipeline(
            try #require(page.runs.first),
            projectID: Support.projectID
        )

        #expect(pipeline.id == GitHubActionsFixtures.failedRunID)
        #expect(pipeline.iid == 393_573)
        #expect(pipeline.projectID == Support.projectID)
        #expect(
            pipeline.name == "CI: Add reauthentication to Hikvision"
        )
        #expect(pipeline.ref == "hikvision-core-02-reauth")
        #expect(pipeline.status.rawValue == "failed")
        #expect(pipeline.source == "pull_request")
        #expect(pipeline.user?.username == "baylanger")
        #expect(
            pipeline.safeWebURL?.absoluteString
                == "https://github.com/home-assistant/core/actions/runs/44940199534"
        )
        // run_started_at 19:18:13 .. updated_at 19:27:47
        #expect(pipeline.duration == 574)
        #expect(pipeline.finishedAt != nil)
        #expect(pipeline.route?.pipelineID == pipeline.id)
    }

    @Test("Running and queued runs have no finish time or duration")
    func mapsActiveRuns() throws {
        let page = try Support.decodeRuns()
        let running = GitLabPipeline(
            page.runs[5],
            projectID: Support.projectID
        )
        let queued = GitLabPipeline(
            page.runs[6],
            projectID: Support.projectID
        )

        #expect(running.status.rawValue == "running")
        #expect(running.finishedAt == nil)
        #expect(running.duration == nil)
        #expect(queued.status.rawValue == "pending")
        #expect(queued.finishedAt == nil)
        #expect(running.detailCacheLifetime == .active)
    }

    @Test("A run named like its title keeps the plain workflow name")
    func titleDoesNotRepeat() throws {
        let page = try Support.decodeRuns()
        // cli/cli "Dependabot PR Triage Scheduler": name == display_title
        let pipeline = GitLabPipeline(
            page.runs[1],
            projectID: Support.projectID
        )
        #expect(pipeline.name == "Dependabot PR Triage Scheduler")
    }

    @Test("Maps jobs into one synthetic stage in start order")
    func mapsJobs() throws {
        let jobs = try Support.decodeJobs().jobs
        #expect(jobs.count == 8)

        let mapped = jobs.map {
            GitLabPipelineJob($0, projectID: Support.projectID)
        }
        #expect(Set(mapped.map(\.stage)) == ["Jobs"])

        let failedJob = try #require(
            mapped.first {
                $0.id == GitHubActionsFixtures.failedRunJobID
            }
        )
        #expect(failedJob.name == "Run prek checks")
        #expect(failedJob.status.rawValue == "failed")
        // started 19:18:41, completed 19:20:01
        #expect(failedJob.duration == 80)
        #expect(failedJob.pipeline?.id == GitHubActionsFixtures.failedRunID)
        #expect(failedJob.artifactSummary.artifacts.isEmpty)

        let skipped = try #require(
            mapped.first { $0.status.rawValue == "skipped" }
        )
        #expect(skipped.status.title == "Skipped")
    }

    @Test("The stage projector keeps a single stage for GitHub jobs")
    func projectsSingleStage() async throws {
        let jobs = try Support.decodeJobs().jobs.map {
            GitLabPipelineJob($0, projectID: Support.projectID)
        }
        let stages = await GitLabPipelineStageProjector.project(
            jobs: jobs,
            triggerJobs: []
        )
        #expect(stages.count == 1)
        #expect(stages.first?.name == "Jobs")
        #expect(stages.first?.rows.count == 8)
    }
}

// MARK: - Loader requests

@Suite("GitHub pipeline loaders")
struct GitHubPipelineLoaderTests {
    private func runsReply(
        link: String? = nil
    ) -> GitHubRoutingTransport.Reply {
        .init(
            body: Data(GitHubActionsFixtures.runsPageJSON.utf8),
            headers: link.map { ["Link": $0] } ?? [:]
        )
    }

    @Test("Overview asks for a single latest run and maps it")
    func latestRun() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/repos/home-assistant/core/actions/runs?per_page=1":
                    runsReply()
            ]
        )
        let adapters = Support.makeAdapters(transport)

        let latest = try await adapters.overview.loadLatestPipeline(
            projectID: Support.projectID
        )

        #expect(latest?.id == GitHubActionsFixtures.failedRunID)
        let request = try #require(transport.requests.first)
        #expect(
            request.url?.absoluteString
                == "https://api.github.com/repos/home-assistant/core/actions/runs?per_page=1"
        )
        #expect(
            request.value(forHTTPHeaderField: "Authorization")
                == "Bearer pat-secret"
        )
    }

    @Test("Run list follows the Link header with the query intact")
    func runListPagination() async throws {
        let nextPath =
            "/repositories/212613049/actions/runs?per_page=3&page=2"
        let transport = GitHubRoutingTransport(
            routes: [
                "/repos/home-assistant/core/actions/runs?per_page=30":
                    runsReply(
                        link: GitHubActionsFixtures.runsLinkHeader
                    ),
                nextPath: runsReply(),
            ]
        )
        let adapters = Support.makeAdapters(transport)

        let first = try await adapters.overview.loadPipelinesPage(
            projectID: Support.projectID,
            after: nil
        )
        #expect(first.items.count == 7)
        #expect(first.totalCount == 2500)
        let next = try #require(first.nextPageURL)

        let second = try await adapters.overview.loadPipelinesPage(
            projectID: Support.projectID,
            after: next
        )
        #expect(second.items.count == 7)
        #expect(second.nextPageURL == nil)

        let urls = transport.requests.compactMap {
            $0.url?.absoluteString
        }
        #expect(
            urls.last
                == "https://api.github.com/repositories/212613049/actions/runs?per_page=3&page=2"
        )
    }

    @Test("A pagination URL on another host is rejected before any request")
    func rejectsForeignPagination() async throws {
        let transport = GitHubRoutingTransport(routes: [:])
        let adapters = Support.makeAdapters(transport)
        let foreign = try #require(
            URL(string: "https://evil.example.com/actions/runs?page=2")
        )

        await #expect(throws: ProviderError.self) {
            try await adapters.overview.loadPipelinesPage(
                projectID: Support.projectID,
                after: foreign
            )
        }
        #expect(transport.requests.isEmpty)
    }

    @Test("Exhausted rate limit surfaces as a rate-limit error")
    func rateLimit() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/repos/home-assistant/core/actions/runs?per_page=30":
                    .init(
                        body: Data(#"{"message":"rate limit"}"#.utf8),
                        statusCode: 403,
                        headers: [
                            "X-RateLimit-Remaining": "0",
                            "Retry-After": "60",
                        ]
                    )
            ]
        )
        let adapters = Support.makeAdapters(transport)

        await #expect(
            throws: ProviderError.api(
                .rateLimited(retryAfterSeconds: 60)
            )
        ) {
            try await adapters.overview.loadPipelinesPage(
                projectID: Support.projectID,
                after: nil
            )
        }
    }

    @Test("An empty repository yields an empty list and no latest run")
    func noRuns() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/repos/home-assistant/core/actions/runs?per_page=30":
                    .init(
                        body: Data(
                            #"{"total_count":0,"workflow_runs":[]}"#.utf8
                        )
                    ),
                "/repos/home-assistant/core/actions/runs?per_page=1":
                    .init(
                        body: Data(
                            #"{"total_count":0,"workflow_runs":[]}"#.utf8
                        )
                    ),
            ]
        )
        let adapters = Support.makeAdapters(transport)

        let page = try await adapters.overview.loadPipelinesPage(
            projectID: Support.projectID,
            after: nil
        )
        #expect(page.items.isEmpty)
        #expect(
            try await adapters.overview.loadLatestPipeline(
                projectID: Support.projectID
            ) == nil
        )
    }

    @Test("Jobs request asks for the latest attempt and sorts by start")
    func jobsRequestAndOrder() async throws {
        let jobsPath =
            "/repos/home-assistant/core/actions/runs/44940199534/jobs?filter=latest&per_page=100"
        let transport = GitHubRoutingTransport(
            routes: [
                jobsPath: .init(
                    body: Data(
                        GitHubActionsFixtures.failedRunJobsJSON.utf8
                    )
                )
            ]
        )
        let adapters = Support.makeAdapters(transport)

        let page = try await adapters.pipelines.loadPipelineJobsPage(
            at: try Support.route(
                pipelineID: GitHubActionsFixtures.failedRunID
            ),
            after: nil
        )

        #expect(page.items.count == 8)
        #expect(page.totalCount == 27)
        let starts = page.items.compactMap(\.startedAt)
        #expect(starts == starts.sorted())
        #expect(
            page.items.first?.name == "Collect information & changes data"
        )
    }

    @Test("Jobs belonging to another run are rejected")
    func rejectsForeignJobs() async throws {
        let jobsPath =
            "/repos/home-assistant/core/actions/runs/1/jobs?filter=latest&per_page=100"
        let transport = GitHubRoutingTransport(
            routes: [
                jobsPath: .init(
                    body: Data(
                        GitHubActionsFixtures.failedRunJobsJSON.utf8
                    )
                )
            ]
        )
        let adapters = Support.makeAdapters(transport)

        await #expect(throws: ProviderError.api(.invalidResponse)) {
            try await adapters.pipelines.loadPipelineJobsPage(
                at: try Support.route(pipelineID: 1),
                after: nil
            )
        }
    }

    @Test("First-page callbacks deliver one network page")
    func firstPageEvent() async throws {
        let jobsPath =
            "/repos/home-assistant/core/actions/runs/44940199534/jobs?filter=latest&per_page=100"
        let transport = GitHubRoutingTransport(
            routes: [
                jobsPath: .init(
                    body: Data(
                        GitHubActionsFixtures.failedRunJobsJSON.utf8
                    )
                )
            ]
        )
        let adapters = Support.makeAdapters(transport)
        let delivered = Mutex<[Int]>([])

        try await adapters.pipelines.loadPipelineJobsFirstPage(
            at: try Support.route(
                pipelineID: GitHubActionsFixtures.failedRunID
            ),
            cacheLifetime: .completed,
            refreshBehavior: .always
        ) { event in
            #expect(event.source == .network)
            delivered.withLock { $0.append(event.page.items.count) }
        }

        #expect(delivered.withLock { $0 } == [8])
    }

    @Test("Loads a single run and validates its identity")
    func loadsRun() async throws {
        let runs = try Support.decodeRuns().runs
        let body = try JSONSerialization.data(
            withJSONObject: [
                "id": runs[0].id,
                "head_sha": runs[0].headSHA,
                "status": "completed",
                "conclusion": "failure",
                "name": "CI",
            ] as [String: Any]
        )
        let transport = GitHubRoutingTransport(
            routes: [
                "/repos/home-assistant/core/actions/runs/44940199534":
                    .init(body: body),
                "/repos/home-assistant/core/actions/runs/5":
                    .init(body: body),
            ]
        )
        let adapters = Support.makeAdapters(transport)
        let received = Mutex<[GitLabPipeline]>([])

        try await adapters.pipelines.loadPipeline(
            at: try Support.route(
                pipelineID: GitHubActionsFixtures.failedRunID
            ),
            cacheLifetime: .completed,
            refreshBehavior: .always
        ) { event in
            received.withLock { $0.append(event.value) }
        }
        #expect(received.withLock { $0 }.first?.status.rawValue == "failed")

        // The server answering with another run id is not trusted.
        await #expect(throws: ProviderError.api(.invalidResponse)) {
            try await adapters.pipelines.loadPipeline(
                at: try Support.route(pipelineID: 5),
                cacheLifetime: .completed,
                refreshBehavior: .always
            ) { _ in }
        }
    }

    @Test("Trigger jobs are empty and the test report is not available")
    func unsupportedSurfaces() async throws {
        let adapters = Support.makeAdapters(
            GitHubRoutingTransport(routes: [:])
        )
        let route = try Support.route(pipelineID: 1)

        let page = try await adapters.pipelines
            .loadPipelineTriggerJobsPage(
                at: route,
                capability: .preferred,
                after: nil
            )
        #expect(page.page.items.isEmpty)

        await #expect(throws: ProviderError.api(.notFound)) {
            try await adapters.pipelines.loadPipelineTestReport(
                at: route
            )
        }
    }
}

// MARK: - Tag count

@Suite("GitHub project overview tag count")
struct GitHubTagCountTests {
    private func tagsReply(
        count: Int,
        link: String? = nil
    ) -> GitHubRoutingTransport.Reply {
        let items = (0..<count).map { index in
            #"{"name":"v\#(index)","commit":{"sha":"abc\#(index)"}}"#
        }
        return .init(
            body: Data(("[\(items.joined(separator: ","))]").utf8),
            headers: link.map { ["Link": $0] } ?? [:]
        )
    }

    @Test("Counts a full listing from the Link rel=last page")
    func fullListing() async throws {
        let link = #"<https://api.github.com/repos/home-assistant/core/tags?per_page=100&page=2>; rel="next", <https://api.github.com/repos/home-assistant/core/tags?per_page=100&page=9>; rel="last""#
        let transport = GitHubRoutingTransport(
            routes: [
                "/repos/home-assistant/core/tags?per_page=100":
                    tagsReply(count: 100, link: link)
            ]
        )
        let adapters = Support.makeAdapters(transport)

        let count = try await adapters.overview.loadTagCount(
            projectID: Support.projectID
        )

        #expect(count == 8 * 100 + 100)
    }

    @Test("Counts a short single page by its items alone")
    func shortPage() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/repos/home-assistant/core/tags?per_page=100":
                    tagsReply(count: 7)
            ]
        )
        let adapters = Support.makeAdapters(transport)

        let count = try await adapters.overview.loadTagCount(
            projectID: Support.projectID
        )

        #expect(count == 7)
    }

    @Test("Counts an empty listing as zero")
    func emptyListing() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/repos/home-assistant/core/tags?per_page=100":
                    tagsReply(count: 0)
            ]
        )
        let adapters = Support.makeAdapters(transport)

        let count = try await adapters.overview.loadTagCount(
            projectID: Support.projectID
        )

        #expect(count == 0)
    }
}

// MARK: - Client request construction

@Suite("GitHub REST client relative pagination paths")
struct GitHubRESTClientPaginationPathTests {
    @Test("A path with an embedded query keeps `?` unescaped")
    func keepsQuery() throws {
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: GitHubRoutingTransport(routes: [:])
        )

        let request = try client.urlRequest(
            for: GitHubRESTRequest<Data>(
                path: "repositories/1/actions/runs?per_page=3&page=2"
            ) { $0 }
        )

        #expect(
            request.url?.absoluteString
                == "https://api.github.com/repositories/1/actions/runs?per_page=3&page=2"
        )
    }

    @Test("Explicit query items still work for plain paths")
    func plainQuery() throws {
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: GitHubRoutingTransport(routes: [:])
        )

        let request = try client.urlRequest(
            for: GitHubRESTRequest<Data>(
                path: "repos/o/r/actions/runs",
                query: [("per_page", "30")]
            ) { $0 }
        )

        #expect(
            request.url?.absoluteString
                == "https://api.github.com/repos/o/r/actions/runs?per_page=30"
        )
    }
}

// MARK: - Job log

@Suite("GitHub job log loading")
struct GitHubJobLogTests {
    @Test("Strips the BOM and per-line timestamps, keeps everything else")
    func normalizesLog() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(
                path: "gh-log-" + UUID().uuidString,
                directoryHint: .isDirectory
            )
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = directory.appending(path: "raw")
        try Data(GitHubActionsFixtures.failedJobLog.utf8)
            .write(to: source)

        let output = try GitHubJobLogNormalizer.normalize(
            fileAt: source,
            into: directory
        )

        let text = try String(
            contentsOf: output.fileURL,
            encoding: .utf8
        )
        let lines = text.split(
            separator: "\n",
            omittingEmptySubsequences: false
        )
        #expect(lines.first == "Current runner version: '2.338.2'")
        #expect(lines[1] == "##[group]Runner Image Provisioner")
        #expect(lines.contains("Error: prek exited with code 1"))
        // GitHub's own prefixes are gone; timestamps emitted by the
        // tool inside the log line are content and stay.
        #expect(lines.allSatisfy { !$0.hasPrefix("2026-11-21T19:18") })
        #expect(
            lines.contains {
                $0.hasPrefix("2026-11-21T19:19:58.074820Z TRACE")
            }
        )
        // ANSI escapes survive for the terminal sanitizer.
        #expect(text.contains("\u{1B}[36;1m"))
        #expect(output.byteCount == text.utf8.count)
        #expect(!FileManager.default.fileExists(atPath: source.path))
    }

    @Test("Lines without a timestamp, and a final unterminated line, pass through")
    func keepsPlainLines() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(
                path: "gh-log-" + UUID().uuidString,
                directoryHint: .isDirectory
            )
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = directory.appending(path: "raw")
        try Data(
            [
                "no timestamp here",
                "2026-11-21T19:18:41Z whole seconds",
                "2026-11-21T19:18:41.5Z",
                "2026-11-21 19:18:41 not iso",
                "2026-11-21T19:18:41.9411371Z last",
            ].joined(separator: "\n").utf8
        ).write(to: source)

        let output = try GitHubJobLogNormalizer.normalize(
            fileAt: source,
            into: directory
        )
        let text = try String(
            contentsOf: output.fileURL,
            encoding: .utf8
        )

        #expect(
            text == [
                "no timestamp here",
                "whole seconds",
                "",
                "2026-11-21 19:18:41 not iso",
                "last",
            ].joined(separator: "\n")
        )
    }

    @Test("Downloads, normalizes, indexes and caches a log")
    func loadsLog() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "gh-trace-" + UUID().uuidString,
            directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileGitLabJobTraceStore(rootDirectory: root)

        let downloader = StubLogDownloader(
            outcome: .body(Data(GitHubActionsFixtures.failedJobLog.utf8))
        )
        let transport = GitHubRoutingTransport(routes: [:])
        let adapters = Support.makeAdapters(transport)
        let loader = GitHubJobTraceLoader(
            client: adapters.client,
            resolver: adapters.resolver,
            downloader: downloader,
            store: store
        )
        let key = try Self.traceKey(
            jobID: GitHubActionsFixtures.failedRunJobID
        )

        let descriptor = try await loader.loadTrace(for: key)

        let request = try #require(await downloader.lastRequest)
        #expect(
            request.url?.absoluteString
                == "https://api.github.com/repos/home-assistant/core/actions/jobs/136955613613/logs"
        )
        #expect(
            request.value(forHTTPHeaderField: "Authorization")
                == "Bearer pat-secret"
        )
        #expect(descriptor.lineCount > 5)
        #expect(
            descriptor.firstLikelyFailure != nil,
            "the error annotation should be found"
        )
        #expect(await loader.cachedDescriptor(for: key) == descriptor)
        #expect(
            await downloader.maximumByteCount
                == GitLabJobTraceIndexer.maximumTraceByteCount
        )
    }

    @Test("Reads job status and ordered steps; only finished steps carry a duration")
    func loadsProgress() async throws {
        let json = #"""
        {"id": 9, "run_id": 5, "name": "build", "status": "in_progress",
         "conclusion": null,
         "steps": [
          {"name": "Run tests", "number": 3, "status": "in_progress",
           "conclusion": null, "started_at": "2026-11-21T19:19:00Z",
           "completed_at": null},
          {"name": "Set up job", "number": 1, "status": "completed",
           "conclusion": "success", "started_at": "2026-11-21T19:18:41Z",
           "completed_at": "2026-11-21T19:18:44Z"},
          {"name": "Checkout", "number": 2, "status": "completed",
           "conclusion": "failure", "started_at": "2026-11-21T19:18:44Z",
           "completed_at": "2026-11-21T19:19:00Z"}
         ]}
        """#
        let transport = GitHubRoutingTransport(
            routes: [
                "/repos/home-assistant/core/actions/jobs/9":
                    .init(body: Data(json.utf8))
            ]
        )
        let adapters = Support.makeAdapters(transport)
        let loader = GitHubJobTraceLoader(
            client: adapters.client,
            resolver: adapters.resolver,
            downloader: StubLogDownloader(outcome: .body(Data())),
            store: FileGitLabJobTraceStore(
                rootDirectory: FileManager.default.temporaryDirectory
            )
        )

        let progress = try #require(
            await loader.loadProgress(for: try Self.traceKey(jobID: 9))
        )

        #expect(progress.status.rawValue == "running")
        #expect(progress.steps.map(\.number) == [1, 2, 3])
        #expect(
            progress.steps.map(\.status.rawValue)
                == ["success", "failed", "running"]
        )
        #expect(progress.steps.map(\.duration) == [3, 16, nil])
    }

    @Test("A failed progress request reads as no progress")
    func progressFailureIsNil() async throws {
        let adapters = Support.makeAdapters(
            GitHubRoutingTransport(routes: [:])
        )
        let loader = GitHubJobTraceLoader(
            client: adapters.client,
            resolver: adapters.resolver,
            downloader: StubLogDownloader(outcome: .body(Data())),
            store: FileGitLabJobTraceStore(
                rootDirectory: FileManager.default.temporaryDirectory
            )
        )

        #expect(
            await loader.loadProgress(for: try Self.traceKey(jobID: 9))
                == nil
        )
    }

    @Test(
        "Maps download failures to trace errors",
        arguments: [
            (GitLabHTTPFileDownloadError.unsuccessfulStatus(404), GitLabJobTraceLoadError.noTrace),
            (.unsuccessfulStatus(410), .noTrace),
            (.unsuccessfulStatus(401), .session(.api(.unauthenticated))),
            (.unsuccessfulStatus(403), .session(.api(.forbidden))),
            (.responseTooLarge, .tooLarge),
            (.incompleteResponse, .incomplete),
        ]
    )
    func mapsDownloadFailures(
        failure: GitLabHTTPFileDownloadError,
        expected: GitLabJobTraceLoadError
    ) async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "gh-trace-" + UUID().uuidString,
            directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileGitLabJobTraceStore(rootDirectory: root)
        let adapters = Support.makeAdapters(
            GitHubRoutingTransport(routes: [:])
        )
        let loader = GitHubJobTraceLoader(
            client: adapters.client,
            resolver: adapters.resolver,
            downloader: StubLogDownloader(outcome: .failure(failure)),
            store: store
        )
        let key = try Self.traceKey(jobID: 9)

        await #expect(throws: expected) {
            try await loader.loadTrace(for: key)
        }
        #expect(await store.descriptor(for: key) == nil)
    }

    @Test("Redirect refusals surface as an unsafe redirect")
    func unsafeRedirect() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "gh-trace-" + UUID().uuidString,
            directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let adapters = Support.makeAdapters(
            GitHubRoutingTransport(routes: [:])
        )
        let loader = GitHubJobTraceLoader(
            client: adapters.client,
            resolver: adapters.resolver,
            downloader: RedirectRefusingDownloader(),
            store: FileGitLabJobTraceStore(rootDirectory: root)
        )

        await #expect(throws: GitLabJobTraceLoadError.unsafeRedirect) {
            try await loader.loadTrace(for: try Self.traceKey(jobID: 9))
        }
    }

    private static func traceKey(
        jobID: Int
    ) throws -> GitLabJobTraceKey {
        GitLabJobTraceKey(
            accountID: GitLabAccountID(
                host: try GitLabHost("gitlab.example.com"),
                userID: 7
            ),
            route: try #require(
                GitLabJobTraceRoute(
                    projectID: Support.projectID,
                    jobID: jobID
                )
            )
        )
    }
}

private actor StubLogDownloader: GitLabHTTPFileDownloading {
    enum Outcome: Sendable {
        case body(Data)
        case failure(GitLabHTTPFileDownloadError)
    }

    private let outcome: Outcome
    private(set) var lastRequest: URLRequest?
    private(set) var maximumByteCount: Int?

    init(outcome: Outcome) {
        self.outcome = outcome
    }

    func download(
        for request: URLRequest,
        maximumByteCount: Int,
        temporaryDirectory: URL
    ) async throws -> GitLabHTTPDownloadedFile {
        lastRequest = request
        self.maximumByteCount = maximumByteCount
        switch outcome {
        case let .failure(error):
            throw error
        case let .body(data):
            let url = temporaryDirectory.appending(
                path: "download-" + UUID().uuidString
            )
            try data.write(to: url)
            let response = HTTPURLResponse(
                url: request.url ?? url,
                statusCode: 200,
                httpVersion: "HTTP/2",
                headerFields: nil
            )!
            return GitLabHTTPDownloadedFile(
                fileURL: url,
                response: response,
                byteCount: data.count
            )
        }
    }
}

private struct RedirectRefusingDownloader: GitLabHTTPFileDownloading {
    func download(
        for request: URLRequest,
        maximumByteCount: Int,
        temporaryDirectory: URL
    ) async throws -> GitLabHTTPDownloadedFile {
        throw GitLabHTTPFileRedirectError.unsafeDestination
    }
}
