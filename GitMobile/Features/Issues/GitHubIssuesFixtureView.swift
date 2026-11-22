#if DEBUG
    import SwiftUI

    /// GitHub project Issues (list, detail with comments) driven by the
    /// real GitHub adapters over a transport that serves the captured
    /// responses in `GitHubIssuesFixtures`; no account and no GitHub
    /// network traffic. Avatars and images load from their public hosts
    /// without any credential. Launch with `g3_github_issues_fixture`;
    /// `g3_github_issues_detail` opens a closed issue (completed, two
    /// assignees), `g3_github_issues_reactions` an open one with
    /// reactions and five comments, `g3_github_issues_image` one with an
    /// embedded image.
    struct GitHubIssuesFixtureView: View {
        private let accountID = GitLabAccountID(
            host: try! GitLabHost("github.com"),
            userID: 1
        )
        private let loader:
            GitHubIssueLoaderAdapter<GitHubIssuesFixtureTransport>
        private let discussions:
            GitHubDiscussionLoaderAdapter<GitHubIssuesFixtureTransport>
        private let reactions: GitHubReactionLoaderAdapter
        private let markdownImageLoader: any GitLabMarkdownImageLoading
        private let avatarImageLoader: any GitLabAvatarImageLoading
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

        /// Shared across re-initialisations of this view: the detail
        /// screen keeps the first loader instance, so the reaction
        /// counters must live outside any one instance.
        private static let rollups = GitHubReactionRollupStore()

        private static let project = Project(
            id: GitHubIssuesFixtures.repositoryID,
            name: "cli",
            nameWithNamespace: "cli / cli",
            pathWithNamespace: GitHubIssuesFixtures.repositoryPath,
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
                transport: GitHubIssuesFixtureTransport()
            )
            let resolver = GitHubRepositoryPathResolver(client: client)
            resolver.remember(
                repositoryID: GitHubIssuesFixtures.repositoryID,
                fullPath: GitHubIssuesFixtures.repositoryPath
            )
            let rollups = Self.rollups
            loader = GitHubIssueLoaderAdapter(
                client: client,
                resolver: resolver,
                reactions: rollups
            )
            discussions = GitHubDiscussionLoaderAdapter(
                client: client,
                resolver: resolver,
                reactions: rollups
            )
            reactions = GitHubReactionLoaderAdapter(store: rollups)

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
            if arguments.contains("g3_github_issues_detail") {
                detailView(GitHubIssuesFixtures.closedCompletedNumber)
            } else if arguments.contains("g3_github_issues_reactions") {
                detailView(GitHubIssuesFixtures.openIssueNumber)
            } else if arguments.contains("g3_github_issues_image") {
                detailView(GitHubIssuesFixtures.imageIssueNumber)
            } else if arguments.contains("g3_github_issues_comments") {
                // The lower half of the detail (people, reactions,
                // comments) without scrolling: the simulator has no
                // scripted gestures.
                GitHubIssueLowerHalfFixture(
                    number: GitHubIssuesFixtures.closedCompletedNumber,
                    loader: loader,
                    discussions: discussions,
                    reactions: reactions,
                    accountID: accountID,
                    appSession: appSession
                )
            } else {
                GitLabProjectIssuesView(
                    project: Self.project,
                    apiAccess: GitHubProvider.manifest.issueAPIAccess(
                        .readWrite
                    ),
                    loader: loader,
                    discussionLoader: discussions,
                    discussionMutator:
                        GitHubUnavailableDiscussionService(),
                    reactionService: reactions,
                    editService: GitHubUnavailableResourceEditService(),
                    issueStatusService:
                        GitHubUnavailableIssueStatusService(),
                    issueCreationService:
                        GitHubUnavailableIssueCreationService(),
                    accountID: accountID,
                    appSession: appSession,
                    onResourceEdited: { _ in }
                )
            }
        }

        private func detailView(_ number: Int) -> some View {
            GitLabIssueDetailView(
                route: GitLabIssueRoute(
                    projectID: GitHubIssuesFixtures.repositoryID,
                    issueIID: number
                ),
                loader: loader,
                discussionLoader: discussions,
                discussionMutator:
                    GitHubUnavailableDiscussionService(),
                reactionService: reactions,
                editService: GitHubUnavailableResourceEditService(),
                issueStatusService:
                    GitHubUnavailableIssueStatusService(),
                accountID: accountID,
                appSession: appSession,
                onResourceEdited: { _ in }
            )
        }
    }

    private struct GitHubIssueLowerHalfFixture: View {
        let number: Int
        let loader: any GitLabIssueLoading
        let discussions: any GitLabDiscussionLoading
        let reactions: any GitLabEmojiReactionLoading
            & GitLabEmojiReactionMutating
        let accountID: GitLabAccountID
        let appSession: AppSession

        @State private var issue: GitLabIssue?
        @State private var model: GitLabDiscussionsModel?

        var body: some View {
            ScrollView {
                DetailScrollContent {
                    if let issue, let model {
                        GitLabEmojiReactionView(
                            awardable: .resource(
                                .issue(issue.route)
                            ),
                            currentUserID: accountID.userID,
                            apiAccess: .readOnly,
                            loader: reactions,
                            mutator: reactions,
                            accountID: accountID,
                            appSession: appSession
                        )
                        DetailSection(title: "People") {
                            VStack(alignment: .leading, spacing: 14) {
                                APIUserRow(
                                    user: issue.author,
                                    role: "Author"
                                )
                                ForEach(issue.assignees) {
                                    APIUserRow(
                                        user: $0,
                                        role: "Assignee"
                                    )
                                }
                            }
                        }
                        GitLabDiscussionSection(
                            model: model,
                            resource: .issue(issue.route),
                            accountID: accountID,
                            webURL: issue.safeWebURL,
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
                let route = GitLabIssueRoute(
                    projectID: GitHubIssuesFixtures.repositoryID,
                    issueIID: number
                )
                issue = try? await loader.loadIssue(at: route)
                let model = GitLabDiscussionsModel(
                    resource: .issue(route),
                    loader: discussions
                )
                self.model = model
                await model.loadIfNeeded()
            }
        }
    }

    nonisolated struct GitHubIssuesFixtureTransport: GitLabHTTPTransport {
        func data(
            for request: URLRequest
        ) async throws -> (Data, URLResponse) {
            let url = request.url!
            let path = url.path
            let components = path.split(separator: "/").map(String.init)
            let query = URLComponents(
                url: url,
                resolvingAgainstBaseURL: false
            )?.queryItems ?? []
            let base = "repos/cli/cli"

            let body: Data
            if path.hasPrefix("/search/issues") {
                body = Data(GitHubIssuesFixtures.searchJSON.utf8)
            } else if path == "/\(base)/issues" {
                let state = query.first { $0.name == "state" }?.value
                body = Data(
                    (state == "closed"
                        ? GitHubIssuesFixtures.closedListJSON
                        : GitHubIssuesFixtures.openListJSON).utf8
                )
            } else if
                components.count == 5,
                components[3] == "issues",
                let issue = issue(number: components[4])
            {
                body = issue
            } else if
                components.count == 6,
                components[3] == "issues",
                components[5] == "comments"
            {
                body = Data(comments(number: components[4]).utf8)
            } else {
                return (Data(), response(url, 404))
            }
            return (body, response(url, 200))
        }

        private func issue(number: String) -> Data? {
            guard let number = Int(number) else {
                return nil
            }
            for json in [
                GitHubIssuesFixtures.openListJSON,
                GitHubIssuesFixtures.closedListJSON,
            ] {
                guard
                    let items = try? JSONSerialization.jsonObject(
                        with: Data(json.utf8)
                    ) as? [[String: Any]],
                    let item = items.first(where: {
                        $0["number"] as? Int == number
                    })
                else {
                    continue
                }
                return try? JSONSerialization.data(withJSONObject: item)
            }
            return nil
        }

        private func comments(number: String) -> String {
            switch Int(number) {
            case GitHubIssuesFixtures.closedCompletedNumber:
                GitHubIssuesFixtures.comments15019JSON
            case GitHubIssuesFixtures.openIssueNumber:
                GitHubIssuesFixtures.comments15113JSON
            case GitHubIssuesFixtures.imageIssueNumber:
                GitHubIssuesFixtures.comments14817JSON
            default:
                "[]"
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
