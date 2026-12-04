import Foundation
import Testing

@testable import GitMobile

// MARK: - Support

private enum TrackingSupport {
    static let projectID = 12_888_993
    static let runsPath =
        "/repos/home-assistant/core/actions/runs"

    static func clientAndResolver(
        _ transport: GitHubRoutingTransport
    ) -> (
        GitHubRESTClient<GitHubRoutingTransport>,
        GitHubRepositoryPathResolver<GitHubRoutingTransport>
    ) {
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
        return (client, resolver)
    }

    static func overview(
        _ transport: GitHubRoutingTransport
    ) -> GitHubProjectOverviewAdapter<GitHubRoutingTransport> {
        let (client, resolver) = clientAndResolver(transport)
        return GitHubProjectOverviewAdapter(
            client: client,
            resolver: resolver
        )
    }

    static func runsPage(
        _ runs: [[String: Any]]
    ) throws -> GitHubRoutingTransport.Reply {
        .init(
            body: try JSONSerialization.data(
                withJSONObject: [
                    "total_count": runs.count,
                    "workflow_runs": runs,
                ] as [String: Any]
            )
        )
    }

    static func run(
        id: Int,
        status: String,
        conclusion: String? = nil,
        branch: String = "dev",
        runAttempt: Int? = nil,
        runStartedAt: String? = nil,
        updatedAt: String = "2026-11-21T19:30:00Z"
    ) -> [String: Any] {
        var run: [String: Any] = [
            "id": id,
            "name": "CI",
            "head_branch": branch,
            "head_sha": "5fcbf6404301911d504d96614bc8f6eaedb31d98",
            "run_number": id % 1000,
            "status": status,
            "created_at": "2026-11-21T19:18:13Z",
            "updated_at": updatedAt,
            "html_url":
                "https://github.com/home-assistant/core/actions/runs/\(id)",
        ]
        run["conclusion"] = conclusion
        if let runAttempt {
            run["run_attempt"] = runAttempt
        }
        if let runStartedAt {
            run["run_started_at"] = runStartedAt
        }
        return run
    }
}

// MARK: - Finder (subscriptions)

@Suite("GitHub pipeline finder for subscriptions")
struct GitHubPipelineFinderTests {
    @Test("Asks for the branch and prefers the newest run still moving")
    func prefersActiveRun() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                TrackingSupport.runsPath + "?per_page=10&branch=dev":
                    try TrackingSupport.runsPage([
                        TrackingSupport.run(
                            id: 3,
                            status: "completed",
                            conclusion: "success"
                        ),
                        TrackingSupport.run(
                            id: 2,
                            status: "in_progress"
                        ),
                        TrackingSupport.run(id: 1, status: "queued"),
                    ])
            ]
        )

        let latest = try await TrackingSupport.overview(transport)
            .latestPipeline(
                projectID: TrackingSupport.projectID,
                ref: "dev"
            )

        #expect(latest?.id == 2)
        #expect(latest?.status.isActivelyChanging == true)
        #expect(transport.requests.count == 1)
    }

    @Test("Falls back to the newest run, and follows the whole project without a ref")
    func newestWhenNothingMoves() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                TrackingSupport.runsPath + "?per_page=10":
                    try TrackingSupport.runsPage([
                        TrackingSupport.run(
                            id: 9,
                            status: "completed",
                            conclusion: "failure"
                        ),
                        TrackingSupport.run(
                            id: 8,
                            status: "completed",
                            conclusion: "success"
                        ),
                    ])
            ]
        )

        let latest = try await TrackingSupport.overview(transport)
            .latestPipeline(
                projectID: TrackingSupport.projectID,
                ref: nil
            )

        #expect(latest?.id == 9)
    }

    @Test("A repository without runs has nothing to follow")
    func noRuns() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                TrackingSupport.runsPath + "?per_page=10&branch=dev":
                    try TrackingSupport.runsPage([])
            ]
        )

        let latest = try await TrackingSupport.overview(transport)
            .latestPipeline(
                projectID: TrackingSupport.projectID,
                ref: "dev"
            )

        #expect(latest == nil)
    }

    @Test("The found run satisfies the subscription that asked for it")
    func matchesSubscription() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                TrackingSupport.runsPath + "?per_page=10&branch=dev":
                    try TrackingSupport.runsPage([
                        TrackingSupport.run(id: 2, status: "in_progress")
                    ])
            ]
        )
        let latest = try #require(
            try await TrackingSupport.overview(transport)
                .latestPipeline(
                    projectID: TrackingSupport.projectID,
                    ref: "dev"
                )
        )
        let accountID = GitLabAccountID(
            host: try GitLabHost("github.com"),
            userID: 1
        )

        for ref in ["dev", nil] {
            let subscription = PipelineSubscription(
                accountID: accountID,
                projectID: TrackingSupport.projectID,
                projectPath: "home-assistant/core",
                ref: ref
            )
            #expect(subscription.matches(latest))
        }
        #expect(
            PipelineSubscription(
                accountID: accountID,
                projectID: TrackingSupport.projectID,
                projectPath: "home-assistant/core",
                ref: "main"
            ).matches(latest) == false
        )
    }
}

// MARK: - Live Activity state

@Suite("GitHub runs in Live Activity state")
struct GitHubActivityStateTests {
    @Test(
        "Run status and conclusion map to the activity status",
        arguments: [
            ("in_progress", nil, PipelineActivityStatus.running),
            ("queued", nil, .waiting),
            ("waiting", nil, .waiting),
            ("completed", "success", .passed),
            ("completed", "failure", .failed),
            ("completed", "timed_out", .failed),
            ("completed", "cancelled", .canceled),
            ("completed", "skipped", .skipped),
            ("completed", "action_required", .manual),
            ("brand_new_status", nil, .unknown),
        ] as [(String, String?, PipelineActivityStatus)]
    )
    func mapsStatus(
        status: String,
        conclusion: String?,
        expected: PipelineActivityStatus
    ) {
        let ci = GitHubActionsStatusMapping.ciStatus(
            status: status,
            conclusion: conclusion
        )
        #expect(PipelineActivityStateMapper.status(for: ci) == expected)
    }

    @Test("Attributes name the repository and link to the run")
    func attributes() throws {
        let data = try JSONSerialization.data(
            withJSONObject: TrackingSupport.run(
                id: 44_940_199_534,
                status: "in_progress"
            )
        )
        let run = try JSONDecoder.withGitHubDates().decode(
            GitHubWorkflowRun.self,
            from: data
        )
        let pipeline = GitLabPipeline(
            run,
            projectID: TrackingSupport.projectID
        )

        let attributes = PipelineActivityStateMapper.attributes(
            for: pipeline
        )

        #expect(attributes.projectPath == "home-assistant/core")
        #expect(attributes.ref == "dev")
        #expect(attributes.webURL == run.htmlURL)
        #expect(
            attributes.deepLink
                == SharedDeepLink.content(try #require(run.htmlURL))
        )
    }

    @Test("A re-run resets the same run back to an active status")
    func normalizesRerunRestart() throws {
        // The run was success (attempt 1, finished); after "Re-run all
        // jobs" GitHub keeps the run id and bumps the attempt.
        let rerun = try JSONDecoder.withGitHubDates().decode(
            GitHubWorkflowRun.self,
            from: Data(
                try JSONSerialization.data(
                    withJSONObject: TrackingSupport.run(
                        id: 501,
                        status: "queued",
                        conclusion: nil,
                        runAttempt: 2,
                        runStartedAt: "2026-11-21T20:00:00Z",
                        updatedAt: "2026-11-21T20:00:05Z"
                    )
                )
            )
        )
        let pipeline = GitLabPipeline(
            rerun,
            projectID: TrackingSupport.projectID
        )

        #expect(pipeline.id == 501)
        #expect(pipeline.status.isActivelyChanging)
        #expect(pipeline.status.rawValue == "pending")
        #expect(pipeline.finishedAt == nil)
        #expect(pipeline.duration == nil)
    }

    @Test("GitLab and GitHub web URLs both give a project path")
    func projectPaths() throws {
        func path(_ url: String) throws -> String? {
            PipelineActivityStateMapper.projectPath(
                from: try #require(URL(string: url))
            )
        }
        #expect(
            try path("https://gitlab.com/a/b/c/-/pipelines/7")
                == "a/b/c"
        )
        #expect(
            try path("https://github.com/o/r/actions/runs/7")
                == "o/r"
        )
        #expect(try path("https://github.com/o/r") == nil)
    }
}

// MARK: - Deep links

@Suite("GitHub run deep links")
struct GitHubDeepLinkTests {
    private let github = try! GitLabHost("https://github.com")

    @Test("A run URL opens the pipeline, with or without a job or stage")
    func parsesRunURLs() throws {
        let cases: [(String, GitLabDeepLinkTarget)] = [
            (
                "https://github.com/o/r/actions/runs/44940199534",
                .pipeline(
                    pathWithNamespace: "o/r",
                    pipelineID: 44_940_199_534
                )
            ),
            (
                "https://github.com/o/r/actions/runs/7/job/99",
                .pipeline(pathWithNamespace: "o/r", pipelineID: 7)
            ),
            (
                "https://github.com/o/r/actions/runs/7#stage=0",
                .pipeline(
                    pathWithNamespace: "o/r",
                    pipelineID: 7,
                    focusStageIndex: 0
                )
            ),
        ]
        for (url, target) in cases {
            #expect(
                GitLabDeepLinkParser.parse(
                    try #require(URL(string: url)),
                    for: github
                ) == .supported(target)
            )
        }
    }

    @Test("A malformed run id is unsupported, GitLab URLs are untouched")
    func edgeCases() throws {
        let bad = try #require(
            URL(string: "https://github.com/o/r/actions/runs/abc")
        )
        #expect(
            GitLabDeepLinkParser.parse(bad, for: github)
                == .unsupported(bad)
        )

        let gitLab = try GitLabHost("https://gitlab.com")
        #expect(
            GitLabDeepLinkParser.parse(
                try #require(
                    URL(string: "https://gitlab.com/g/p/-/pipelines/7")
                ),
                for: gitLab
            ) == .supported(
                .pipeline(pathWithNamespace: "g/p", pipelineID: 7)
            )
        )
        #expect(
            GitLabDeepLinkParser.parse(
                try #require(URL(string: "https://github.com/o/r")),
                for: github
            ) == .supported(.project(pathWithNamespace: "o/r"))
        )
    }

    @Test("A Live Activity link finds the GitHub account")
    func liveActivityLinkMatchesAccount() throws {
        let account = GitLabAccountID(host: github, userID: 5)
        let web = try #require(
            URL(
                string: "https://github.com/o/r/actions/runs/7"
            )
        )

        let decision = GitLabDeepLinkAccountMatcher.decision(
            for: SharedDeepLink.content(web),
            accounts: [account],
            activeAccountID: account
        )

        #expect(
            decision
                == .open(
                    accountID: account,
                    target: .pipeline(
                        pathWithNamespace: "o/r",
                        pipelineID: 7
                    ),
                    sourceURL: web
                )
        )
    }
}

// MARK: - Home loader

@Suite("GitHub Home pipelines loader")
struct GitHubHomePipelinesLoaderTests {
    private func repository(
        id: Int,
        fullPath: String,
        archived: Bool = false
    ) -> [String: Any] {
        [
            "id": id,
            "name": String(fullPath.split(separator: "/").last ?? ""),
            "full_name": fullPath,
            "owner": ["id": 1, "login": "o"],
            "archived": archived,
            "html_url": "https://github.com/\(fullPath)",
        ]
    }

    private func loader(
        _ transport: GitHubRoutingTransport
    ) -> GitHubHomePipelinesLoader<GitHubRoutingTransport> {
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport
        )
        return GitHubHomePipelinesLoader(
            client: client,
            resolver: GitHubRepositoryPathResolver(client: client)
        )
    }

    private func reply(
        _ object: Any,
        status: Int = 200
    ) throws -> GitHubRoutingTransport.Reply {
        .init(
            body: try JSONSerialization.data(withJSONObject: object),
            statusCode: status
        )
    }

    @Test("Recent repositories become Home projects, archived ones are skipped")
    func loadsProjects() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/user/repos?sort=pushed&per_page=10": try reply([
                    repository(id: 1, fullPath: "o/live"),
                    repository(id: 2, fullPath: "o/old", archived: true),
                ])
            ]
        )

        let projects = try await loader(transport).loadProjects()

        #expect(projects.map(\.id) == [1])
        #expect(projects.first?.pathWithNamespace == "o/live")
        #expect(
            projects.first?.webURL
                == URL(string: "https://github.com/o/live")
        )
    }

    @Test("The home model fills from runs of several repositories, newest first")
    @MainActor
    func fillsHomeModel() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/user/repos?sort=pushed&per_page=10": try reply([
                    repository(id: 1, fullPath: "o/a"),
                    repository(id: 2, fullPath: "o/b"),
                    repository(id: 3, fullPath: "o/no-actions"),
                ]),
                "/repos/o/a/actions/runs?per_page=3": try reply([
                    "total_count": 1,
                    "workflow_runs": [
                        TrackingSupport.run(
                            id: 10,
                            status: "in_progress",
                            updatedAt: "2026-11-21T19:00:00Z"
                        )
                    ],
                ]),
                "/repos/o/b/actions/runs?per_page=3": try reply([
                    "total_count": 1,
                    "workflow_runs": [
                        TrackingSupport.run(
                            id: 20,
                            status: "completed",
                            conclusion: "failure",
                            updatedAt: "2026-11-21T20:00:00Z"
                        )
                    ],
                ]),
                "/repos/o/no-actions/actions/runs?per_page=3":
                    try reply(["message": "Not Found"], status: 404),
            ]
        )
        let model = HomePipelinesModel(
            loader: loader(transport),
            accountID: nil,
            isAccountCurrent: { true }
        )

        await model.loadIfNeeded()

        #expect(model.status == .loaded)
        #expect(model.pipelines.map(\.id) == [20, 10])
        #expect(model.activePipelines.map(\.id) == [10])
        #expect(model.failedPipelines.map(\.id) == [20])
        #expect(
            model.pipelines.first?.project.pathWithNamespace == "o/b"
        )
    }

    @Test("An expired token still fails the whole load")
    func authenticationFailurePropagates() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/user/repos?sort=pushed&per_page=10": try reply(
                    ["message": "Bad credentials"],
                    status: 401
                )
            ]
        )

        await #expect(throws: ProviderError.api(.unauthenticated)) {
            try await loader(transport).loadProjects()
        }
    }

    @Test("GitHub manifest serves tracking and Home pipelines")
    func manifest() {
        #expect(GitHubProvider.manifest.supports(.pipelineTracking))
        #expect(GitHubProvider.manifest.supports(.homePipelines))
        #expect(HomeModule.activePipelines.isSupported(by: GitHubProvider.manifest))
    }
}
