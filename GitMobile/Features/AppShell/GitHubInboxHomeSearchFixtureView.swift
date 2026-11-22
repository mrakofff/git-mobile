#if DEBUG
    import SwiftUI

    /// GitHub Inbox / Home / Search (G5) driven by the real adapters
    /// over a transport that serves the fixtures. The notifications
    /// payloads are the synthetic `GitHubNotificationsFixtures` (the
    /// endpoint needs a token); the search payloads are the captured
    /// `GitHubSearchFixtures`. Launch with
    /// `g5_github_inbox_fixture`, `g5_github_home_fixture` or
    /// `g5_github_search_fixture`; no account and no GitHub network.
    struct GitHubInboxHomeSearchFixtureView: View {
        private let accountID = GitLabAccountID(
            host: try! GitLabHost("github.com"),
            userID: 1
        )
        private let transport = GitHubG5FixtureTransport()

        var body: some View {
            let arguments =
                ProcessInfo.processInfo.arguments
            NavigationStack {
                if arguments.contains(
                    "g5_github_home_fixture"
                ) {
                    home
                } else if arguments.contains(
                    "g5_github_search_fixture"
                ) {
                    search
                } else {
                    inbox
                }
            }
            .environment(
                \.providerManifest,
                GitHubProvider.manifest
            )
        }

        // MARK: Inbox

        private var inbox: some View {
            let model = TodosModel(
                loader: GitHubNotificationTodoAdapter(
                    client: fixtureClient()
                ),
                mutator: GitHubNotificationTodoAdapter(
                    client: fixtureClient()
                ),
                apiAccess: .readOnly
            )
            return TodosView(
                model: model,
                screenTitle: "Inbox",
                usesInboxEmptyState: true,
                issueLoader: PlaceholderLoaders.issues,
                mergeRequestLoader: PlaceholderLoaders
                    .mergeRequests,
                mergeRequestApprovalService:
                    GitHubUnavailableMergeRequestApprovalService(),
                mergeRequestMergeService:
                    GitHubUnavailableMergeRequestMergeService(),
                pipelineLoader: GitHubPipelineLoaderAdapter(
                    client: fixtureClient(),
                    resolver: fixtureResolver()
                ),
                discussionLoader:
                    GitHubUnavailableDiscussionService(),
                discussionMutator:
                    GitHubUnavailableDiscussionService(),
                reactionService: PlaceholderLoaders.reactions,
                editService:
                    GitHubUnavailableResourceEditService(),
                issueStatusService:
                    GitHubUnavailableIssueStatusService(),
                accountID: accountID,
                appSession: fixtureAppSession(),
                onResourceEdited: { _ in }
            )
        }

        // MARK: Home

        private var home: some View {
            let model = HomeDashboardModel(
                loader: GitHubHomeDashboardLoader(
                    client: fixtureClient(),
                    resolver: fixtureResolver()
                )
            )
            return HomeDashboardFixtureContent(
                model: model
            )
        }

        // MARK: Search

        private var search: some View {
            let model = GitLabGlobalSearchModel(
                accountID: accountID,
                loader: GitHubSearchLoader(
                    client: fixtureClient(),
                    resolver: fixtureResolver()
                )
            )
            return GitLabGlobalSearchView(
                model: model,
                accountID: accountID,
                appSession: fixtureAppSession()
            )
        }

        // MARK: Fixture wiring

        private func fixtureClient()
            -> GitHubRESTClient<GitHubG5FixtureTransport>
        {
            GitHubRESTClient(
                host: GitHubHost.cloud,
                authorization:
                    .personalAccessToken("fixture"),
                transport: transport
            )
        }

        private func fixtureResolver()
            -> GitHubRepositoryPathResolver<
                GitHubG5FixtureTransport
            > {
            GitHubRepositoryPathResolver(
                client: fixtureClient()
            )
        }

        private func fixtureAppSession() -> AppSession {
            AppSession(
                credentialStore: KeychainGitLabCredentialStore(),
                accountIndexStore:
                    UserDefaultsGitLabAccountIndexStore(),
                responseCache: FileGitLabResponseCache(),
                discussionDraftStore:
                    FileGitLabDiscussionDraftStore(),
                resourceEditDraftStore:
                    FileGitLabResourceEditDraftStore(),
                issueCreationDraftStore:
                    FileGitLabIssueCreationDraftStore()
            )
        }
    }

    /// Loaders the fixture screens never drive (only referenced by
    /// the shared screen signatures); every call answers the
    /// unavailability error, same as the spike stubs.
    private enum PlaceholderLoaders {
        static let issues = PlaceholderIssueLoader()
        static let mergeRequests =
            PlaceholderMergeRequestLoader()
        static let reactions = GitHubReactionLoaderAdapter(
            store: GitHubReactionRollupStore()
        )
    }

    private struct PlaceholderIssueLoader: GitLabIssueLoading {
        func loadIssuesPage(
            for mode: GitLabIssueListMode,
            after nextPageURL: URL?
        ) async throws(GitLabSessionClientError)
            -> GitLabIssuePage
        {
            throw .api(.notFound)
        }

        func loadProjectIssuesPage(
            projectID: Int,
            state: GitLabProjectIssueState,
            after nextPageURL: URL?
        ) async throws(GitLabSessionClientError)
            -> GitLabResourcePage<GitLabIssue>
        {
            throw .api(.notFound)
        }

        func loadIssue(
            at route: GitLabIssueRoute
        ) async throws(GitLabSessionClientError)
            -> GitLabIssue
        {
            throw .api(.notFound)
        }
    }

    private struct PlaceholderMergeRequestLoader:
        GitLabMergeRequestLoading,
        GitLabMergeRequestApprovalLoading,
        GitLabMergeRequestDiffLoading,
        GitLabMergeRequestDiffSummaryLoading
    {
        func loadMergeRequestsPage(
            for mode: GitLabMergeRequestListMode,
            after nextPageURL: URL?
        ) async throws(GitLabSessionClientError)
            -> GitLabMergeRequestPage
        {
            throw .api(.notFound)
        }

        func loadProjectMergeRequestsPage(
            projectID: Int,
            state: GitLabProjectMergeRequestState,
            after nextPageURL: URL?
        ) async throws(GitLabSessionClientError)
            -> GitLabResourcePage<GitLabMergeRequest>
        {
            throw .api(.notFound)
        }

        func loadMergeRequest(
            at route: GitLabMergeRequestRoute
        ) async throws(GitLabSessionClientError)
            -> GitLabMergeRequest
        {
            throw .api(.notFound)
        }

        func loadMergeRequestApproval(
            at route: GitLabMergeRequestRoute
        ) async throws(GitLabSessionClientError)
            -> GitLabMergeRequestApprovalAvailability
        {
            .unavailable
        }

        func loadMergeRequestDiffsPage(
            at route: GitLabMergeRequestRoute,
            headSHA: String,
            after nextPageURL: URL?
        ) async throws(GitLabSessionClientError)
            -> GitLabMergeRequestDiffPage
        {
            throw .api(.notFound)
        }

        func loadMergeRequestDiffSummary(
            mergeRequestID: Int
        ) async throws(GitLabSessionClientError)
            -> GitLabMergeRequestDiffSummaryAvailability
        {
            .unavailable
        }
    }

    /// The dashboard preview cards over the fixture loader.
    private struct HomeDashboardFixtureContent: View {
        let model: HomeDashboardModel

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let user = model.user {
                        Text("Signed in as \(user.username)")
                            .font(.appFootnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(
                        HomeDashboardSection.displayedCases,
                        id: \.self
                    ) { section in
                        sectionCard(section)
                    }
                }
                .padding(16)
            }
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await model.loadIfNeeded()
            }
        }

        @ViewBuilder
        private func sectionCard(
            _ section: HomeDashboardSection
        ) -> some View {
            VStack(alignment: .leading, spacing: 8) {
                Text(section.title)
                    .font(.appSubheadline.weight(.semibold))
                switch model.state(for: section) {
                case .idle, .loading:
                    Text("Loading…")
                        .font(.appFootnote)
                        .foregroundStyle(.secondary)
                case let .loaded(items):
                    if items.isEmpty {
                        Text(section.emptyMessage)
                            .font(.appFootnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(items, id: \.id) {
                            item in
                            Text(item.title)
                                .font(.appFootnote)
                        }
                    }
                case .failed:
                    Text("Could not load.")
                        .font(.appFootnote)
                        .foregroundStyle(.red)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .glassEffect(
                .regular.interactive(),
                in: .rect(cornerRadius: 16)
            )
        }
    }

    /// Serves the G5 fixture payloads by request path; anything
    /// else (detail loads from the fixture rows) answers 200 with
    /// an empty list where the UI tolerates it, 404 otherwise.
    nonisolated struct GitHubG5FixtureTransport:
        GitLabHTTPTransport
    {
        /// `GitHubSearchFixtures.repositoriesJSON` wraps one
        /// captured repository object in a search envelope; the
        /// repository list endpoints answer the bare object in an
        /// array, so the object is reshaped here for `/user/repos`
        /// and `/user/starred`.
        static var capturedRepositoryArray: String {
            guard
                let data = GitHubSearchFixtures
                    .repositoriesJSON
                    .data(using: .utf8),
                let envelope = try? JSONSerialization
                    .jsonObject(with: data)
                    as? [String: Any],
                let items = envelope["items"]
                    as? [[String: Any]],
                let arrayData = try? JSONSerialization
                    .data(withJSONObject: items),
                let array = String(
                    data: arrayData,
                    encoding: .utf8
                )
            else {
                return "[]"
            }
            return array
        }

        func data(
            for request: URLRequest
        ) async throws -> (Data, URLResponse) {
            let url = request.url!
            let path = url.path
            let queryItems =
                URLComponents(
                    url: url,
                    resolvingAgainstBaseURL: false
                )?.queryItems ?? []
            let queryValue = {
                name in
                queryItems.first {
                    $0.name == name
                }?.value
            }

            func reply(
                _ body: Data,
                _ status: Int = 200
            ) -> (Data, URLResponse) {
                (
                    body,
                    HTTPURLResponse(
                        url: url,
                        statusCode: status,
                        httpVersion: "HTTP/2",
                        headerFields: nil
                    )!
                )
            }

            if path == "/notifications" {
                let all = queryValue("all") == "true"
                return reply(
                    Data(
                        (all
                            ? GitHubNotificationsFixtures
                                .doneJSON
                            : GitHubNotificationsFixtures
                                .pendingJSON)
                            .utf8
                    )
                )
            }
            if path.hasPrefix("/notifications/threads/") {
                return reply(
                    Data(
                        GitHubNotificationsFixtures
                            .doneJSON.utf8
                    ),
                    205
                )
            }
            if path == "/notifications" && request
                .httpMethod == "PUT"
            {
                return reply(
                    Data("{}".utf8),
                    202
                )
            }
            if path == "/search/issues" {
                let query = queryValue("q") ?? ""
                if query.contains("type:pr") {
                    return reply(
                        Data(
                            GitHubSearchFixtures
                                .pullRequestsJSON.utf8
                        )
                    )
                }
                return reply(
                    Data(
                        GitHubSearchFixtures.issuesJSON
                            .utf8
                    )
                )
            }
            if path == "/search/repositories" {
                return reply(
                    Data(
                        GitHubSearchFixtures
                            .repositoriesJSON.utf8
                    )
                )
            }
            if path == "/search/users" {
                return reply(
                    Data(
                        GitHubSearchFixtures.usersJSON
                            .utf8
                    )
                )
            }
            if path == "/user/repos" || path == "/user/starred"
            {
                // The list endpoints answer an array of
                // repositories, not a search envelope; reuse
                // the captured repository object as the only
                // element.
                let repositories = Self
                    .capturedRepositoryArray
                return reply(
                    Data(
                        repositories.utf8
                    )
                )
            }
            if path == "/user" {
                return reply(
                    Data(
                        #"{"login":"fixture-user","id":101,"name":"Fixture User","avatar_url":"https://avatars.githubusercontent.com/u/101?v=4"}"#
                            .utf8
                    )
                )
            }
            return reply(
                Data(
                    #"{"message":"Not Found"}"#.utf8
                ),
                404
            )
        }
    }
#endif
