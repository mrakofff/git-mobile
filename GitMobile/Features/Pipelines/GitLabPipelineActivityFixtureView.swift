#if DEBUG
    import SwiftUI

    /// Pipeline detail backed by a loader whose pipeline advances every
    /// poll (running, jobs finishing one by one, then an outcome), to
    /// exercise the pipeline Live Activity without a GitLab instance.
    /// Launch with `e7_pipeline_activity_fixture`; add
    /// `e7_pipeline_fails` for a failing outcome, and
    /// `e7_pipeline_second_activity` to also start a second activity
    /// (shows the minimal Dynamic Island presentation), and
    /// `e7_pipeline_focus_stage` to open with the last stage focused.
    struct GitLabPipelineActivityFixtureView: View {
        private let accountID = GitLabAccountID(
            host: try! GitLabHost("gitlab.example.com"),
            userID: 7
        )
        private let loader = GitLabPipelineProgressingLoader(
            fails: ProcessInfo.processInfo.arguments.contains(
                "e7_pipeline_fails"
            )
        )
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

        @Environment(PipelineActivityTracker.self)
        private var tracker: PipelineActivityTracker?

        var body: some View {
            NavigationStack {
                GitLabPipelineDetailView(
                    route: GitLabPipelineRoute(
                        projectID: 42,
                        pipelineID: 9000,
                        focusStageIndex: ProcessInfo.processInfo
                            .arguments.contains(
                                "e7_pipeline_focus_stage"
                            ) ? 2 : nil
                    )!,
                    cacheLifetime: .active,
                    loader: loader,
                    accountID: accountID,
                    appSession: appSession,
                    apiAccess: .readWrite,
                    isAccountCurrent: { true }
                )
            }
            .task {
                registerFixtureAccount()
                await startSecondActivityIfRequested()
            }
        }

        /// Lets subscriptions follow the progressing fixture pipeline.
        private func registerFixtureAccount() {
            let accountID = accountID
            let loader = loader
            tracker?.register(
                accountID: accountID,
                makeSource: { route in
                    PipelineDetailActivitySource(
                        accountID: accountID,
                        route: route,
                        loader: loader
                    )
                },
                finder: loader
            )
        }

        private func startSecondActivityIfRequested() async {
            guard
                ProcessInfo.processInfo.arguments.contains(
                    "e7_pipeline_second_activity"
                ),
                let tracker,
                let pipeline = try? JSONDecoder().decode(
                    GitLabPipeline.self,
                    from: Data(
                        """
                        {"id": 9001, "iid": 77, "project_id": 42,
                         "sha": "abc", "ref": "release/2.0",
                         "status": "running",
                         "web_url": "https://gitlab.example.com/acme/web-app/-/pipelines/9001"}
                        """.utf8
                    )
                ),
                let route = pipeline.route
            else {
                return
            }
            let loader = loader
            let accountID = accountID
            _ = await tracker.start(
                PipelineActivityTracker.Key(
                    accountID: accountID,
                    route: route
                ),
                pipeline: pipeline,
                stages: [],
                isProActive: true
            ) {
                PipelineDetailActivitySource(
                    accountID: accountID,
                    route: route,
                    loader: loader
                )
            }
        }
    }

    private nonisolated struct GitLabPipelineProgressingLoader:
        GitLabPipelineLoading,
        GitLabProjectPipelineFinding,
        Sendable
    {
        /// One step per two 15 s polls.
        private static let stepSeconds: TimeInterval = 40

        let fails: Bool
        private let startedAt = Date()

        private var step: Int {
            Int(Date().timeIntervalSince(startedAt) / Self.stepSeconds)
        }

        // jobs: build | lint, unit (test) | deploy
        private var statuses: [String] {
            let outcome = fails ? "failed" : "success"
            switch step {
            case 0:
                return ["running", "created", "created", "created"]
            case 1:
                return ["success", "running", "running", "created"]
            case 2:
                return ["success", "success", "running", "created"]
            default:
                return fails
                    ? ["success", "success", outcome, "skipped"]
                    : ["success", "success", outcome, "success"]
            }
        }

        private var pipelineStatus: String {
            step >= 3 ? (fails ? "failed" : "success") : "running"
        }

        func loadMergeRequestPipelinesPage(
            at route: GitLabMergeRequestRoute,
            after nextPageURL: URL?
        ) async throws(GitLabSessionClientError)
            -> GitLabResourcePage<GitLabPipeline>
        {
            throw .api(.notFound)
        }

        func loadMergeRequestPipelinesFirstPage(
            at route: GitLabMergeRequestRoute,
            refreshBehavior: GitLabCacheRefreshBehavior,
            onPage:
                @escaping @Sendable (
                    GitLabResourcePageEvent<GitLabPipeline>
                ) async -> Void
        ) async throws(GitLabSessionClientError) {
            throw .api(.notFound)
        }

        func latestPipeline(
            projectID: Int,
            ref: String?
        ) async throws(ProviderError) -> GitLabPipeline? {
            guard projectID == 42, ref == nil || ref == "main" else {
                return nil
            }
            return currentPipeline
        }

        func loadPipeline(
            at route: GitLabPipelineRoute,
            cacheLifetime: GitLabPipelineCacheLifetime,
            refreshBehavior: GitLabCacheRefreshBehavior,
            onResponse:
                @escaping @Sendable (
                    GitLabAPIResponseEvent<GitLabPipeline>
                ) async -> Void
        ) async throws(GitLabSessionClientError) {
            await onResponse(
                GitLabAPIResponseEvent(
                    value: currentPipeline,
                    metadata: GitLabResponseMetadata(),
                    source: .network
                )
            )
        }

        private var currentPipeline: GitLabPipeline {
            let timing =
                step >= 3
                ? #""duration": 61,"#
                : #""started_at": "\#(startDate)","#
            return Self.decode(
                """
                {
                  "id": 9000,
                  "iid": 4821,
                  "project_id": 42,
                  "name": "Release train",
                  "sha": "4f4c3e12a9bd349f812056112bed9c3b8c21aabc",
                  "ref": "main",
                  "status": "\(pipelineStatus)",
                  \(timing)
                  "web_url": "https://gitlab.example.com/acme/payments-api/-/pipelines/9000"
                }
                """
            )
        }

        func loadPipelineJobsPage(
            at route: GitLabPipelineRoute,
            after nextPageURL: URL?
        ) async throws(GitLabSessionClientError)
            -> GitLabResourcePage<GitLabPipelineJob>
        {
            let names = [
                (904, "deploy", "deploy"),
                (903, "unit", "test"),
                (902, "lint", "test"),
                (901, "build", "build"),
            ]
            let statuses = statuses.reversed()
            let jobs: [GitLabPipelineJob] = Self.decode(
                "["
                    + zip(names, statuses).map { entry, status in
                        """
                        {"id": \(entry.0), "name": "\(entry.1)",
                         "stage": "\(entry.2)", "status": "\(status)",
                         "pipeline": {"id": 9000, "project_id": 42}}
                        """
                    }.joined(separator: ",")
                    + "]"
            )
            return GitLabResourcePage(
                items: jobs,
                nextPageURL: nil,
                totalCount: jobs.count
            )
        }

        func loadPipelineJobsFirstPage(
            at route: GitLabPipelineRoute,
            cacheLifetime: GitLabPipelineCacheLifetime,
            refreshBehavior: GitLabCacheRefreshBehavior,
            onPage:
                @escaping @Sendable (
                    GitLabResourcePageEvent<GitLabPipelineJob>
                ) async -> Void
        ) async throws(GitLabSessionClientError) {
            let page = try await loadPipelineJobsPage(
                at: route,
                after: nil
            )
            await onPage(
                GitLabResourcePageEvent(page: page, source: .network)
            )
        }

        func loadPipelineTriggerJobsPage(
            at route: GitLabPipelineRoute,
            capability: GitLabPipelineTriggerJobsCapability,
            after nextPageURL: URL?
        ) async throws(GitLabSessionClientError)
            -> GitLabPipelineTriggerJobsPage
        {
            GitLabPipelineTriggerJobsPage(
                page: GitLabResourcePage(
                    items: [],
                    nextPageURL: nil,
                    totalCount: 0
                ),
                capability: capability
            )
        }

        func loadPipelineTriggerJobsFirstPage(
            at route: GitLabPipelineRoute,
            capability: GitLabPipelineTriggerJobsCapability,
            cacheLifetime: GitLabPipelineCacheLifetime,
            refreshBehavior: GitLabCacheRefreshBehavior,
            onPage:
                @escaping @Sendable (
                    GitLabResourcePageEvent<GitLabPipelineTriggerJob>
                ) async -> Void
        ) async throws(GitLabSessionClientError)
            -> GitLabPipelineTriggerJobsCapability
        {
            capability
        }

        func loadPipelineTestReport(
            at route: GitLabPipelineRoute
        ) async throws(GitLabSessionClientError)
            -> GitLabPipelineTestReport
        {
            throw .api(.notFound)
        }

        func loadJob(
            projectID: Int,
            jobID: Int
        ) async throws(GitLabSessionClientError)
            -> GitLabPipelineJob
        {
            throw .api(.notFound)
        }

        private var startDate: String {
            ISO8601DateFormatter().string(from: startedAt)
        }

        private static func decode<Value>(
            _ json: String
        ) -> Value where Value: Decodable & Sendable {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try! decoder.decode(
                Value.self,
                from: Data(json.utf8)
            )
        }
    }
#endif
