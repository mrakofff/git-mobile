#if DEBUG
    import SwiftUI

    /// GitHub project Pipelines (runs list, run detail, job log) driven by
    /// the real GitHub adapters over a transport that serves the captured
    /// responses in `GitHubActionsFixtures`; no account or network.
    /// Launch with `g1_github_actions_fixture`.
    ///
    /// The in-progress run's jobs are synthetic (derived from the failed
    /// run's jobs with two of them set to running/queued).
    struct GitHubActionsFixtureView: View {
        private let accountID = GitLabAccountID(
            host: try! GitLabHost("api.github.com"),
            userID: 1
        )
        private let pipelineLoader:
            GitHubPipelineLoaderAdapter<GitHubFixtureTransport>
        private let overviewLoader:
            GitHubProjectOverviewAdapter<GitHubFixtureTransport>
        private let jobTraceLoader: any GitLabJobTraceLoading
        private let actionService:
            GitHubPipelineActionService<GitHubFixtureTransport>
        @State private var appSession = AppSession(
            credentialStore: KeychainGitLabCredentialStore(),
            accountIndexStore: UserDefaultsGitLabAccountIndexStore(),
            responseCache: FileGitLabResponseCache(),
            discussionDraftStore: FileGitLabDiscussionDraftStore(),
            resourceEditDraftStore:
                FileGitLabResourceEditDraftStore(),
            issueCreationDraftStore:
                FileGitLabIssueCreationDraftStore()
        )

        private static let project = Project(
            id: GitHubFixtureTransport.projectID,
            name: "core",
            nameWithNamespace: "home-assistant / core",
            pathWithNamespace: "home-assistant/core",
            webURL: URL(string: "https://github.com/home-assistant/core"),
            readmeURL: nil,
            avatarURL: nil,
            starCount: 0,
            lastActivityAt: Date(timeIntervalSince1970: 0),
            defaultBranch: "dev",
            visibility: .publicAccess,
            namespace: nil,
            issuesAccessLevel: nil,
            mergeRequestsAccessLevel: nil
        )

        init() {
            let client = GitHubRESTClient(
                host: GitHubHost.cloud,
                authorization: .personalAccessToken("fixture"),
                transport: GitHubFixtureTransport()
            )
            let resolver = GitHubRepositoryPathResolver(client: client)
            resolver.remember(
                repositoryID: GitHubFixtureTransport.projectID,
                fullPath: "home-assistant/core"
            )
            pipelineLoader = GitHubPipelineLoaderAdapter(
                client: client,
                resolver: resolver
            )
            overviewLoader = GitHubProjectOverviewAdapter(
                client: client,
                resolver: resolver
            )
            // Actions POST into the fixture transport, which accepts
            // them without changing any state.
            actionService = GitHubPipelineActionService(
                client: client,
                resolver: resolver
            )
            let root = FileManager.default.temporaryDirectory.appending(
                path: "g1-fixture-traces",
                directoryHint: .isDirectory
            )
            jobTraceLoader = GitHubJobTraceLoader(
                client: client,
                resolver: resolver,
                downloader: GitHubFixtureLogDownloader(),
                store: FileGitLabJobTraceStore(rootDirectory: root)
            )
        }

        var body: some View {
            NavigationStack {
                root
            }
            .environment(\.providerManifest, GitHubProvider.manifest)
            .environment(\.gitLabJobTraceLoader, jobTraceLoader)
            .environment(\.gitLabPipelineActionService, actionService)
        }

        /// `g1_github_actions_live_trace` opens a job that "runs" for
        /// about 30 seconds: its steps complete one by one and its log
        /// grows meanwhile; add `g1_live_trace_no_log` and the log
        /// answers 404 until the job finishes, like real GitHub.
        ///
        /// `g1_github_actions_detail` opens the failed run directly,
        /// `g1_github_actions_running` the in-progress one and
        /// `g1_github_actions_trace` the failed job's log (the
        /// simulator has no scripted taps).
        @ViewBuilder
        private var root: some View {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("g1_github_actions_live_trace") {
                traceView(
                    jobID: GitHubFixtureTransport.liveJobID,
                    status: "running"
                )
            } else if arguments.contains("g1_github_actions_trace") {
                traceView(
                    jobID: GitHubActionsFixtures.failedRunJobID,
                    status: "failed"
                )
            } else if arguments.contains("g1_github_actions_detail") {
                detailView(pipelineID: GitHubActionsFixtures.failedRunID)
            } else if
                arguments.contains("g1_github_actions_running"),
                let running = GitHubFixtureTransport.runningRunID
            {
                detailView(pipelineID: running)
            } else {
                GitLabProjectPipelinesView(
                    project: Self.project,
                    overviewLoader: overviewLoader,
                    pipelineLoader: pipelineLoader,
                    accountID: accountID,
                    appSession: appSession,
                    apiAccess: .readWrite,
                    isAccountCurrent: { true }
                )
            }
        }

        private func detailView(pipelineID: Int) -> some View {
            GitLabPipelineDetailView(
                route: GitLabPipelineRoute(
                    projectID: GitHubFixtureTransport.projectID,
                    pipelineID: pipelineID
                )!,
                cacheLifetime: .active,
                loader: pipelineLoader,
                accountID: accountID,
                appSession: appSession,
                apiAccess: .readWrite,
                isAccountCurrent: { true }
            )
        }

        private func traceView(
            jobID: Int,
            status: String
        ) -> some View {
            GitLabJobTraceView(
                accountID: accountID,
                context: GitLabJobTraceContext(
                    route: GitLabJobTraceRoute(
                        projectID: GitHubFixtureTransport.projectID,
                        jobID: jobID
                    )!,
                    jobName: "Run prek checks",
                    status: GitLabCIStatus(rawValue: status),
                    archived: nil,
                    erasedAt: nil,
                    webURL: URL(
                        string: "https://example.com/job"
                    )
                )!,
                loader: jobTraceLoader,
                appSession: appSession,
                isAccountCurrent: { true }
            )
        }
    }

    nonisolated struct GitHubFixtureTransport: GitLabHTTPTransport {
        static let projectID = 12_888_993
        static let liveJobID = 900_000_001
        static let liveStepNames = [
            "Set up job", "Checkout", "Install dependencies",
            "Run tests", "Post checkout",
        ]
        static let liveStepSeconds = 6.0
        static let launchedAt = Date()

        static var runningRunID: Int? {
            runs.first { $0["status"] as? String == "in_progress" }?["id"]
                as? Int
        }

        private static var runs: [[String: Any]] {
            let object = try? JSONSerialization.jsonObject(
                with: Data(GitHubActionsFixtures.runsPageJSON.utf8)
            ) as? [String: Any]
            return object?["workflow_runs"] as? [[String: Any]] ?? []
        }

        func data(
            for request: URLRequest
        ) async throws -> (Data, URLResponse) {
            let url = request.url!
            let path = url.path
            let body: Data
            if request.httpMethod == "POST" {
                return (Data("{}".utf8), response(url, 201))
            } else if let job = job(forPath: path) {
                body = job
            } else if path.hasSuffix("/actions/runs") {
                body = Data(
                    GitHubActionsFixtures.runsPageJSON.utf8
                )
            } else if path.hasSuffix("/jobs") {
                body = jobsBody(forPath: path)
            } else if let run = run(forPath: path) {
                body = run
            } else {
                return (Data(), response(url, 404))
            }
            return (body, response(url, 200))
        }

        private func response(
            _ url: URL,
            _ status: Int
        ) -> HTTPURLResponse {
            HTTPURLResponse(
                url: url,
                statusCode: status,
                httpVersion: "HTTP/2",
                headerFields: nil
            )!
        }

        private func run(forPath path: String) -> Data? {
            guard
                let id = path.split(separator: "/").last
                    .flatMap({ Int($0) }),
                let run = Self.runs.first(where: { $0["id"] as? Int == id })
            else {
                return nil
            }
            return try? JSONSerialization.data(withJSONObject: run)
        }

        private func liveJob() -> Data {
            let elapsed = Date().timeIntervalSince(Self.launchedAt)
            let done = min(
                Self.liveStepNames.count,
                Int(elapsed / Self.liveStepSeconds)
            )
            let steps: [[String: Any]] = Self.liveStepNames
                .enumerated()
                .map { index, name in
                    let isDone = index < done
                    return [
                        "name": name,
                        "number": index + 1,
                        "status": isDone
                            ? "completed"
                            : index == done ? "in_progress" : "queued",
                        "conclusion": isDone ? "success" : NSNull(),
                        "started_at": "2026-11-21T19:18:41Z",
                        "completed_at": isDone
                            ? "2026-11-21T19:18:47Z"
                            : NSNull(),
                    ]
                }
            let finished = done == Self.liveStepNames.count
            let job: [String: Any] = [
                "id": Self.liveJobID,
                "name": "Run prek checks",
                "status": finished ? "completed" : "in_progress",
                "conclusion": finished ? "success" : NSNull(),
                "steps": steps,
            ]
            return (try? JSONSerialization.data(withJSONObject: job))
                ?? Data()
        }

        private func job(forPath path: String) -> Data? {
            if path.hasSuffix("/actions/jobs/\(Self.liveJobID)") {
                return liveJob()
            }
            guard
                path.contains("/actions/jobs/"),
                let object = try? JSONSerialization.jsonObject(
                    with: Data(
                        GitHubActionsFixtures.failedRunJobsJSON.utf8
                    )
                ) as? [String: Any],
                let jobs = object["jobs"] as? [[String: Any]],
                let id = path.split(separator: "/").last
                    .flatMap({ Int($0) }),
                let job = jobs.first(where: { $0["id"] as? Int == id })
            else {
                return nil
            }
            return try? JSONSerialization.data(withJSONObject: job)
        }

        private func jobsBody(forPath path: String) -> Data {
            let components = path.split(separator: "/")
            guard
                components.count >= 2,
                let runID = Int(components[components.count - 2])
            else {
                return Data(#"{"total_count":0,"jobs":[]}"#.utf8)
            }
            let failed = Data(
                GitHubActionsFixtures.failedRunJobsJSON.utf8
            )
            if runID == GitHubActionsFixtures.failedRunID {
                return failed
            }
            guard
                var object = try? JSONSerialization.jsonObject(
                    with: failed
                ) as? [String: Any],
                var jobs = object["jobs"] as? [[String: Any]]
            else {
                return Data(#"{"total_count":0,"jobs":[]}"#.utf8)
            }
            for index in jobs.indices {
                jobs[index]["run_id"] = runID
                if index == 5 {
                    jobs[index]["status"] = "in_progress"
                    jobs[index]["conclusion"] = NSNull()
                    jobs[index]["completed_at"] = NSNull()
                } else if index == 6 {
                    jobs[index]["status"] = "queued"
                    jobs[index]["conclusion"] = NSNull()
                    jobs[index]["completed_at"] = NSNull()
                }
            }
            object["jobs"] = jobs
            return (try? JSONSerialization.data(withJSONObject: object))
                ?? Data()
        }
    }

    nonisolated struct GitHubFixtureLogDownloader:
        GitLabHTTPFileDownloading
    {
        func download(
            for request: URLRequest,
            maximumByteCount: Int,
            temporaryDirectory: URL
        ) async throws -> GitLabHTTPDownloadedFile {
            var log = GitHubActionsFixtures.failedJobLog
            if
                request.url?.path.contains(
                    "/jobs/\(GitHubFixtureTransport.liveJobID)/"
                ) == true
            {
                let elapsed = Date().timeIntervalSince(
                    GitHubFixtureTransport.launchedAt
                )
                if
                    ProcessInfo.processInfo.arguments.contains(
                        "g1_live_trace_no_log"
                    ),
                    elapsed < Double(
                        GitHubFixtureTransport.liveStepNames.count
                    ) * GitHubFixtureTransport.liveStepSeconds
                {
                    throw GitLabHTTPFileDownloadError
                        .unsuccessfulStatus(404)
                }
                log = log
                    .split(
                        separator: "\n",
                        omittingEmptySubsequences: false
                    )
                    .prefix(20 + Int(elapsed * 3))
                    .joined(separator: "\n")
            }
            let data = Data(log.utf8)
            let url = temporaryDirectory.appending(
                path: "download-" + UUID().uuidString
            )
            try data.write(to: url)
            return GitLabHTTPDownloadedFile(
                fileURL: url,
                response: HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: "HTTP/2",
                    headerFields: nil
                )!,
                byteCount: data.count
            )
        }
    }
#endif
