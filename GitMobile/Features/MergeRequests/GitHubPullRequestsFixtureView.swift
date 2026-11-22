#if DEBUG
    import SwiftUI

    /// GitHub project pull requests (list, detail, changed files,
    /// conversation) driven by the real GitHub adapters over a transport
    /// that serves the captured responses in `GitHubPullRequestFixtures`;
    /// no account and no GitHub network traffic. Avatars load from their
    /// public host without any credential. Launch with
    /// `g4_github_pulls_fixture`; further arguments pick the screen:
    /// `g4_github_pulls_detail` (reviewed, blocked), `_draft` (draft with
    /// a failing check), `_conflict` (dirty), `_merged`, `_closed`,
    /// `_status` (the expanded status card), `_conversation` (reviews and
    /// inline threads), `_diff` (changed files of a PR with a current
    /// inline thread), `_binary` (a file without patch).
    struct GitHubPullRequestsFixtureView: View {
        private let accountID = GitLabAccountID(
            host: try! GitLabHost("github.com"),
            userID: 1
        )
        private let loader:
            GitHubMergeRequestLoaderAdapter<GitHubPullRequestFixtureTransport>
        private let discussions:
            GitHubDiscussionLoaderAdapter<GitHubPullRequestFixtureTransport>
        private let pipelines:
            GitHubPipelineLoaderAdapter<GitHubPullRequestFixtureTransport>
        private let repositories:
            GitHubRepositoryLoaderAdapter<GitHubPullRequestFixtureTransport>
        private let reactions: GitHubReactionLoaderAdapter
        private let avatarImageLoader: any GitLabAvatarImageLoading
        private let markdownImageLoader: any GitLabMarkdownImageLoading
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

        private static let rollups = GitHubReactionRollupStore()
        /// Fixture-only second repository for the binary-file sample.
        static let docsRepositoryID = 33_333

        private static let project = Project(
            id: GitHubPullRequestFixtures.repositoryID,
            name: "cli",
            nameWithNamespace: "cli / cli",
            pathWithNamespace: GitHubPullRequestFixtures.repositoryPath,
            webURL: URL(string: "https://github.com/cli/cli"),
            readmeURL: nil,
            avatarURL: nil,
            starCount: 0,
            lastActivityAt: Date(timeIntervalSince1970: 0),
            defaultBranch: "trunk",
            visibility: .publicAccess,
            namespace: nil,
            issuesAccessLevel: nil,
            mergeRequestsAccessLevel: nil
        )

        init() {
            let client = GitHubRESTClient(
                host: GitHubHost.cloud,
                authorization: .personalAccessToken("fixture"),
                transport: GitHubPullRequestFixtureTransport()
            )
            let resolver = GitHubRepositoryPathResolver(client: client)
            resolver.remember(
                repositoryID: GitHubPullRequestFixtures.repositoryID,
                fullPath: GitHubPullRequestFixtures.repositoryPath
            )
            resolver.remember(
                repositoryID: Self.docsRepositoryID,
                fullPath: GitHubPullRequestFixtures.binaryFileRepositoryPath
            )
            loader = GitHubMergeRequestLoaderAdapter(
                client: client,
                resolver: resolver
            )
            discussions = GitHubDiscussionLoaderAdapter(
                client: client,
                resolver: resolver,
                reactions: Self.rollups
            )
            pipelines = GitHubPipelineLoaderAdapter(
                client: client,
                resolver: resolver
            )
            repositories = GitHubRepositoryLoaderAdapter(
                client: client,
                resolver: resolver
            )
            reactions = GitHubReactionLoaderAdapter(store: Self.rollups)

            let policy = GitLabMarkdownImageRequestPolicy()
            let imageLoader = GitLabMarkdownImageLoader(
                accountID: accountID,
                requestPolicy: policy,
                transport: URLSessionGitLabMarkdownImageTransport(
                    requestPolicy: policy
                )
            )
            markdownImageLoader = imageLoader
            avatarImageLoader = GitLabAvatarImageLoader(
                accountID: accountID,
                imageLoader: imageLoader
            )
        }

        var body: some View {
            NavigationStack {
                root
            }
            .environment(\.providerManifest, GitHubProvider.manifest)
            .environment(
                \.gitLabMarkdownRenderer,
                GitLabMarkdownRenderer(rendererVersion: 3)
            )
            .environment(
                \.gitLabMarkdownImageLoader,
                markdownImageLoader
            )
            .environment(\.gitLabAvatarImageLoader, avatarImageLoader)
        }

        @ViewBuilder
        private var root: some View {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("g4_github_pulls_detail") {
                detailView(GitHubPullRequestFixtures.reviewedNumber)
            } else if arguments.contains("g4_github_pulls_draft") {
                detailView(GitHubPullRequestFixtures.draftNumber)
            } else if arguments.contains("g4_github_pulls_conflict") {
                detailView(GitHubPullRequestFixtures.conflictedNumber)
            } else if arguments.contains("g4_github_pulls_merged") {
                detailView(GitHubPullRequestFixtures.mergedNumber)
            } else if arguments.contains("g4_github_pulls_closed") {
                detailView(GitHubPullRequestFixtures.closedDraftNumber)
            } else if arguments.contains("g4_github_pulls_status") {
                StatusFixture(
                    number: GitHubPullRequestFixtures.draftNumber,
                    loader: loader
                )
            } else if arguments.contains("g4_github_pulls_conversation") {
                ConversationFixture(
                    number: GitHubPullRequestFixtures.reviewedNumber,
                    loader: loader,
                    discussions: discussions,
                    reactions: reactions,
                    accountID: accountID,
                    appSession: appSession
                )
            } else if arguments.contains("g4_github_pulls_diff") {
                DiffFixture(
                    route: GitLabMergeRequestRoute(
                        projectID:
                            GitHubPullRequestFixtures.repositoryID,
                        mergeRequestIID:
                            GitHubPullRequestFixtures.commentedNumber
                    ),
                    headSHA: GitHubPullRequestFixtures.commentedHeadSHA,
                    baseSHA: GitHubPullRequestFixtures.commentedBaseSHA,
                    loader: loader,
                    discussions: discussions,
                    reactions: reactions,
                    accountID: accountID,
                    appSession: appSession
                )
            } else if arguments.contains("g4_github_pulls_binary") {
                DiffFixture(
                    route: GitLabMergeRequestRoute(
                        projectID: Self.docsRepositoryID,
                        mergeRequestIID: 20326
                    ),
                    headSHA: "binary",
                    baseSHA: "binary",
                    loader: loader,
                    discussions: discussions,
                    reactions: reactions,
                    accountID: accountID,
                    appSession: appSession
                )
            } else {
                GitLabProjectMergeRequestsView(
                    project: Self.project,
                    loader: loader,
                    approvalService:
                        GitHubUnavailableMergeRequestApprovalService(),
                    mergeService:
                        GitHubUnavailableMergeRequestMergeService(),
                    pipelineLoader: pipelines,
                    discussionLoader: discussions,
                    discussionMutator:
                        GitHubUnavailableDiscussionService(),
                    reactionService: reactions,
                    editService: GitHubUnavailableResourceEditService(),
                    apiAccess: GitHubProvider.manifest
                        .mergeRequestAPIAccess(.readWrite),
                    branchLoader: repositories,
                    creationService:
                        GitHubUnavailableMergeRequestCreationService(),
                    accountID: accountID,
                    appSession: appSession,
                    onResourceEdited: { _ in }
                )
            }
        }

        private func detailView(_ number: Int) -> some View {
            GitLabMergeRequestDetailView(
                route: GitLabMergeRequestRoute(
                    projectID: GitHubPullRequestFixtures.repositoryID,
                    mergeRequestIID: number
                ),
                loader: loader,
                approvalService:
                    GitHubUnavailableMergeRequestApprovalService(),
                mergeService: GitHubUnavailableMergeRequestMergeService(),
                pipelineLoader: pipelines,
                discussionLoader: discussions,
                discussionMutator: GitHubUnavailableDiscussionService(),
                reactionService: reactions,
                editService: GitHubUnavailableResourceEditService(),
                accountID: accountID,
                appSession: appSession,
                onResourceEdited: { _ in }
            )
        }
    }

    // MARK: - Partial screens (the simulator has no scripted gestures)

    /// The status card already expanded.
    private struct StatusFixture: View {
        let number: Int
        let loader: any GitLabMergeRequestLoading

        @State private var mergeRequest: GitLabMergeRequest?

        var body: some View {
            ScrollView {
                DetailScrollContent {
                    if let mergeRequest {
                        GitHubPullRequestStatusView(
                            mergeRequest: mergeRequest,
                            openPipelines: {},
                            initiallyExpanded: true
                        )
                    }
                }
            }
            .task {
                mergeRequest = try? await loader.loadMergeRequest(
                    at: GitLabMergeRequestRoute(
                        projectID: GitHubPullRequestFixtures.repositoryID,
                        mergeRequestIID: number
                    )
                )
            }
        }
    }

    /// Reviews, issue comments and inline threads without scrolling.
    private struct ConversationFixture: View {
        let number: Int
        let loader: any GitLabMergeRequestLoading
        let discussions: any GitLabDiscussionLoading
        let reactions: any GitLabEmojiReactionLoading
            & GitLabEmojiReactionMutating
        let accountID: GitLabAccountID
        let appSession: AppSession

        @State private var mergeRequest: GitLabMergeRequest?
        @State private var model: GitLabDiscussionsModel?

        var body: some View {
            ScrollView {
                DetailScrollContent {
                    if let mergeRequest, let model {
                        GitLabDiscussionSection(
                            model: model,
                            resource: .mergeRequest(mergeRequest.route),
                            accountID: accountID,
                            webURL: mergeRequest.safeWebURL,
                            apiAccess: .readOnly,
                            mutator:
                                GitHubUnavailableDiscussionService(),
                            reactionService: reactions,
                            resolutionModel: nil,
                            appSession: appSession,
                            launchComposer: { _ in }
                        )
                    }
                }
            }
            .task {
                let route = GitLabMergeRequestRoute(
                    projectID: GitHubPullRequestFixtures.repositoryID,
                    mergeRequestIID: number
                )
                mergeRequest = try? await loader.loadMergeRequest(
                    at: route
                )
                let model = GitLabDiscussionsModel(
                    resource: .mergeRequest(route),
                    loader: discussions
                )
                self.model = model
                await model.loadIfNeeded()
            }
        }
    }

    /// The changed-files screen of a pull request, with the discussions
    /// loaded first so inline threads appear on the diff.
    private struct DiffFixture: View {
        let route: GitLabMergeRequestRoute
        let headSHA: String
        let baseSHA: String
        let loader: any GitLabMergeRequestDiffLoading
        let discussions: any GitLabDiscussionLoading
        let reactions: any GitLabEmojiReactionLoading
            & GitLabEmojiReactionMutating
        let accountID: GitLabAccountID
        let appSession: AppSession

        @State private var discussionModel: GitLabDiscussionsModel?

        var body: some View {
            Group {
                if let discussionModel {
                    GitLabMergeRequestDiffListView(
                        route: route,
                        headSHA: headSHA,
                        changesURL: nil,
                        diffVersion:
                            GitLabMergeRequestDiffVersionIdentity(
                                baseSHA: baseSHA,
                                startSHA: baseSHA,
                                headSHA: headSHA
                            ),
                        loader: loader,
                        approvalManagementModel: approvalModel(),
                        mergeModel: mergeModel(),
                        discussionModel: discussionModel,
                        resolutionModel: resolutionModel(
                            discussionModel
                        ),
                        apiAccess: .readOnly,
                        discussionMutator:
                            GitHubUnavailableDiscussionService(),
                        reactionService: reactions,
                        accountID: accountID,
                        appSession: appSession
                    )
                } else {
                    ProgressView()
                }
            }
            .task {
                let model = GitLabDiscussionsModel(
                    resource: .mergeRequest(route),
                    loader: discussions
                )
                await model.loadIfNeeded()
                discussionModel = model
            }
        }

        private func approvalModel()
            -> GitLabMergeRequestApprovalManagementModel
        {
            GitLabMergeRequestApprovalManagementModel(
                route: route,
                accountID: accountID,
                apiAccess: .readOnly,
                service: GitHubUnavailableMergeRequestApprovalService(),
                currentMergeRequest: { nil },
                currentApprovalSummary: { nil },
                isAccountCurrent: { true },
                onMergeRequestReconciled: { _ in },
                onApprovalSummaryReconciled: { _ in }
            )
        }

        private func mergeModel() -> GitLabMergeRequestMergeModel {
            GitLabMergeRequestMergeModel(
                accountID: accountID,
                route: route,
                apiAccess: .readOnly,
                service: GitHubUnavailableMergeRequestMergeService(),
                currentMergeRequest: { nil },
                currentApprovalSummary: { nil },
                isAccountCurrent: { true },
                onMergeRequestReconciled: { _ in },
                onApprovalSummaryReconciled: { _ in },
                onResourceEdited: { _ in }
            )
        }

        private func resolutionModel(
            _ discussionModel: GitLabDiscussionsModel
        ) -> GitLabDiscussionResolutionModel {
            GitLabDiscussionResolutionModel(
                accountID: accountID,
                route: route,
                apiAccess: .readOnly,
                mutator: GitHubUnavailableDiscussionService(),
                isAccountCurrent: { true },
                currentDiscussion: { _ in nil },
                reconcile: { _ in false },
                refreshReadiness: {}
            )
        }
    }

    // MARK: - Transport

    nonisolated struct GitHubPullRequestFixtureTransport:
        GitLabHTTPTransport
    {
        func data(
            for request: URLRequest
        ) async throws -> (Data, URLResponse) {
            let url = request.url!
            let path = url.path
            let components = path.split(separator: "/").map(String.init)
            let query =
                URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems ?? []

            let body: String?
            if path.hasPrefix("/search/issues") {
                body =
                    #"{"total_count":\#(GitHubPullRequestFixtures.openPullRequestSearchTotal),"items":[]}"#
            } else if path == "/repos/github/docs/pulls/20326/files" {
                body = GitHubPullRequestFixtures.filesBinaryJSON
            } else if path == "/repos/github/docs/pulls/20326" {
                body =
                    #"{"id":1,"number":20326,"state":"closed","title":"Update gmail-buttons.png","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z","head":{"ref":"update","sha":"binary"},"base":{"ref":"main","sha":"binary"}}"#
            } else if path.hasPrefix("/repos/github/docs/") {
                body = "[]"
            } else if
                components.count >= 4,
                components[0] == "repos",
                components[1] == "cli",
                components[2] == "cli"
            {
                body = repositoryBody(
                    components: Array(components.dropFirst(3)),
                    query: query
                )
            } else {
                body = nil
            }

            guard let body else {
                return (Data(), response(url, 404))
            }
            return (Data(body.utf8), response(url, 200))
        }

        private func repositoryBody(
            components: [String],
            query: [URLQueryItem]
        ) -> String? {
            func value(_ name: String) -> String? {
                query.first { $0.name == name }?.value
            }

            switch (components.first, components.count) {
            case ("pulls", 1):
                return value("state") == "closed"
                    ? GitHubPullRequestFixtures.closedListJSON
                    : GitHubPullRequestFixtures.openListJSON
            case ("pulls", 2):
                return detail(number: components[1])
            case ("pulls", 3):
                switch (Int(components[1]), components[2]) {
                case (
                    GitHubPullRequestFixtures.reviewedNumber, "reviews"
                ):
                    return GitHubPullRequestFixtures.reviews15100JSON
                case (
                    GitHubPullRequestFixtures.reviewedNumber, "comments"
                ):
                    return GitHubPullRequestFixtures
                        .reviewComments15100JSON
                case (
                    GitHubPullRequestFixtures.commentedNumber, "reviews"
                ):
                    return GitHubPullRequestFixtures.reviews15111JSON
                case (
                    GitHubPullRequestFixtures.commentedNumber, "comments"
                ):
                    return GitHubPullRequestFixtures
                        .reviewComments15111JSON
                case (
                    GitHubPullRequestFixtures.reviewedNumber, "files"
                ):
                    return GitHubPullRequestFixtures.files15100JSON
                case (
                    GitHubPullRequestFixtures.commentedNumber, "files"
                ):
                    return GitHubPullRequestFixtures.files15111JSON
                default:
                    return "[]"
                }
            case ("issues", 3):
                return Int(components[1])
                    == GitHubPullRequestFixtures.commentedNumber
                    ? GitHubPullRequestFixtures.issueComments15111JSON
                    : "[]"
            case ("commits", 3):
                switch (components[1], components[2]) {
                case (
                    GitHubPullRequestFixtures.reviewedHeadSHA,
                    "check-runs"
                ):
                    return GitHubPullRequestFixtures.checkRuns15100JSON
                case (
                    GitHubPullRequestFixtures.draftHeadSHA,
                    "check-runs"
                ):
                    return GitHubPullRequestFixtures.checkRuns14927JSON
                case (
                    GitHubPullRequestFixtures.draftHeadSHA, "status"
                ):
                    return GitHubPullRequestFixtures.status14927JSON
                case (_, "check-runs"):
                    return #"{"total_count":0,"check_runs":[]}"#
                default:
                    return #"{"state":"pending","total_count":0,"statuses":[]}"#
                }
            case ("actions", 2):
                return GitHubPullRequestFixtures.runs14927JSON
            default:
                return nil
            }
        }

        private func detail(number: String) -> String? {
            switch Int(number) {
            case GitHubPullRequestFixtures.reviewedNumber:
                return GitHubPullRequestFixtures.detail15100JSON
            case GitHubPullRequestFixtures.commentedNumber:
                return GitHubPullRequestFixtures.detail15111JSON
            case GitHubPullRequestFixtures.conflictedNumber:
                return GitHubPullRequestFixtures.detail15108JSON
            case GitHubPullRequestFixtures.draftNumber:
                return GitHubPullRequestFixtures.detail14927JSON
            case GitHubPullRequestFixtures.mergedNumber:
                return GitHubPullRequestFixtures.detail15095JSON
            case GitHubPullRequestFixtures.closedDraftNumber:
                return GitHubPullRequestFixtures.detail15128JSON
            default:
                return nil
            }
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
    }
#endif
