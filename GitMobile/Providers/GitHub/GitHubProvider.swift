import Foundation

// The spike serves the read-only horizon (projects, repositories,
// files, commits) with real adapters; everything outside it gets an
// unavailable stub that reports `.api(.notFound)` on every call.

/// Stub for every capability outside the spike's horizons. PR write
/// adapters live in `GitHubPullRequestWriteAdapters.swift`: the diff
/// review bar is gated on `.mergeRequestWrite`, the readiness card on
/// `.mergeRequestApprovals` (served from the PR review list).
nonisolated struct GitHubUnavailableService {
    static func notFound() -> ProviderError {
        // SPIKE: capability not wired for GitHub sessions yet.
        .api(.notFound)
    }
}

nonisolated struct GitHubUnavailableMergeRequestApprovalService:
    GitLabMergeRequestApprovalServing,
    Sendable
{
    func loadLatestMergeRequest(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequest
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadApprovalSummary(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadApprovalDetails(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalDetailsAvailability
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadApprovalDetails(
        at route: GitLabMergeRequestRoute,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabMergeRequestApprovalDetailsAvailability
                >
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadApprovalRule(
        at route: GitLabMergeRequestRoute,
        ruleID: Int
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalRule
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMembersPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectMember
        >
    {
        throw GitHubUnavailableService.notFound()
    }

    func approve(
        at route: GitLabMergeRequestRoute,
        sha: String
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary
    {
        throw GitHubUnavailableService.notFound()
    }

    func unapprove(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalSummary
    {
        throw GitHubUnavailableService.notFound()
    }

    func updateApprovalRule(
        at route: GitLabMergeRequestRoute,
        ruleID: Int,
        replacement:
            GitLabMergeRequestApprovalRuleReplacement
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalRule
    {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailableMergeRequestMergeService:
    GitLabMergeRequestMergeServing,
    Sendable
{
    func preflight(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestMergePreflight
    {
        throw GitHubUnavailableService.notFound()
    }

    func merge(
        at route: GitLabMergeRequestRoute,
        sha: String,
        action:
            GitLabMergeRequestMergeAction
    ) async throws(ProviderError)
        -> GitLabMergeRequest
    {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailableMergeRequestCreationService:
    GitLabMergeRequestCreationServing,
    Sendable
{
    func createMergeRequest(
        projectID: Int,
        input: GitLabMergeRequestCreationInput
    ) async throws(
        ProviderError
    ) -> GitLabMergeRequest {
        throw GitHubUnavailableService.notFound()
    }

    func invalidateAffectedReads(
        projectID: Int
    ) async {}
}

nonisolated struct GitHubUnavailableDiscussionService:
    GitLabDiscussionLoading,
    GitLabDiscussionMutating,
    Sendable
{
    func loadDiscussionsPage(
        for resource: GitLabDiscussionResource,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabDiscussion>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMergeRequestDiscussion(
        at route: GitLabMergeRequestRoute,
        discussionID: String
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussion
    {
        throw .request(
            GitHubUnavailableService.notFound()
        )
    }

    func setMergeRequestDiscussionResolution(
        at route: GitLabMergeRequestRoute,
        discussionID: String,
        resolved: Bool
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussion
    {
        throw .request(
            GitHubUnavailableService.notFound()
        )
    }

    func createDiscussion(
        for resource: GitLabDiscussionResource,
        body: GitLabDiscussionCommentBody
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussion
    {
        throw .request(
            GitHubUnavailableService.notFound()
        )
    }

    func createDiffDiscussion(
        for route: GitLabMergeRequestRoute,
        body: GitLabDiscussionCommentBody,
        position: GitLabDiffLinePosition
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussion
    {
        throw .request(
            GitHubUnavailableService.notFound()
        )
    }

    func reply(
        to discussionID: String,
        in resource: GitLabDiscussionResource,
        body: GitLabDiscussionCommentBody
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussionNote
    {
        throw .request(
            GitHubUnavailableService.notFound()
        )
    }

    func updateNote(
        _ noteID: Int,
        in discussionID: String,
        for resource: GitLabDiscussionResource,
        body: GitLabDiscussionCommentBody
    ) async throws(GitLabDiscussionMutationError)
        -> GitLabDiscussionNote
    {
        throw .request(
            GitHubUnavailableService.notFound()
        )
    }

    func deleteNote(
        _ noteID: Int,
        in discussionID: String,
        for resource: GitLabDiscussionResource
    ) async throws(GitLabDiscussionMutationError) {
        throw .request(
            GitHubUnavailableService.notFound()
        )
    }
}

nonisolated struct GitHubUnavailableIssueStatusService:
    GitLabIssueStatusServing,
    Sendable
{
    func loadStatus(
        at route: GitLabIssueRoute
    ) async throws(ProviderError)
        -> GitLabIssueStatusAvailability
    {
        throw GitHubUnavailableService.notFound()
    }

    func refreshStatus(
        projectPath: String,
        issueIID: Int
    ) async throws(ProviderError)
        -> GitLabIssueStatusAvailability
    {
        throw GitHubUnavailableService.notFound()
    }

    func updateStatus(
        from baseline:
            GitLabIssueStatusSnapshot,
        to selectedStatus:
            GitLabIssueWorkItemStatus
    ) async throws(ProviderError)
        -> GitLabIssueStatusMutationOutcome
    {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailableIssueCreationService:
    GitLabIssueCreationServing,
    Sendable
{
    func loadProject(
        projectID: Int
    ) async throws(ProviderError)
        -> Project
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadProjectsPage(
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<Project>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadProjectsFirstPage(
        search: String?,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    Project
                >
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadLabelsPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectLabel
        >
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadLabelsFirstPage(
        projectID: Int,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabProjectLabel
                >
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadMembersPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectMember
        >
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMembersFirstPage(
        projectID: Int,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabProjectMember
                >
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func createIssue(
        _ input: GitLabIssueCreationInput
    ) async throws(ProviderError)
        -> GitLabIssue
    {
        throw GitHubUnavailableService.notFound()
    }

    func invalidateAffectedReads(
        projectID: Int
    ) async {}
}

nonisolated struct GitHubUnavailableMentionService:
    GitLabMentionSearching,
    Sendable
{
    func searchProjectMembers(
        projectID: Int,
        query: String
    ) async throws(ProviderError)
        -> [GitLabProjectMember]
    {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailableSearchLoader:
    GitLabSearchLoading,
    Sendable
{
    func loadPage(
        scope: GitLabSearchScope,
        query: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabSearchPage
    {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailableResourceEditService:
    GitLabResourceEditing,
    Sendable
{
    func loadLatest(
        _ target: GitLabResourceEditTarget
    ) async throws(ProviderError)
        -> GitLabResourceEditResult
    {
        throw GitHubUnavailableService.notFound()
    }

    func update(
        _ target: GitLabResourceEditTarget,
        changes: GitLabResourceEditChanges
    ) async throws(ProviderError)
        -> GitLabResourceEditResult
    {
        throw GitHubUnavailableService.notFound()
    }

    func invalidateAffectedReads(
        for target: GitLabResourceEditTarget
    ) async {}

    func invalidateProjectLabels(
        projectID: Int
    ) async {}
}

nonisolated struct GitHubUnavailableGroupLoader:
    GitLabGroupLoading,
    Sendable
{
    func loadGroup(
        path: String
    ) async throws(ProviderError) -> GitLabGroup {
        throw GitHubUnavailableService.notFound()
    }

    func loadGroup(
        path: String,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabGroup>
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadSubgroupsPage(
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabGroup>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadSubgroupsFirstPage(
        path: String,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabGroup>
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadProjectsPage(
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<Project>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadProjectsFirstPage(
        path: String,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<Project>
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailableTodoLoader:
    GitLabTodoLoading,
    GitLabTodoMutating,
    Sendable
{
    func loadTodosPage(
        state: GitLabTodoState,
        targetFilter: GitLabTodoTargetFilter,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabTodoPage
    {
        throw GitHubUnavailableService.notFound()
    }

    func markDone(
        id: Int
    ) async throws(ProviderError) -> GitLabTodo {
        throw GitHubUnavailableService.notFound()
    }

    func markAllDone()
        async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailableHomeDashboardLoader:
    HomeDashboardLoading,
    Sendable
{
    func load(
        refreshBehavior: CacheRefreshBehavior,
        onUpdate:
            @escaping @Sendable (
                HomeDashboardLoadUpdate
            ) async -> Void
    )
        async throws(HomeDashboardLoadingError)
    {
        throw .cancelled
    }
}

nonisolated struct GitHubUnavailableMarkdownImageLoader:
    GitLabMarkdownImageLoading,
    Sendable
{
    func image(
        _ request:
            GitLabMarkdownImageLoadRequest
    ) async throws -> GitLabMarkdownDecodedImage {
        struct UnavailableImageError: Error {}
        throw UnavailableImageError()
    }
}

nonisolated struct GitHubUnavailableMarkdownMediaLoader:
    GitLabMarkdownMediaLoading,
    Sendable
{
    func file(
        for request: GitLabMarkdownMediaLoadRequest
    ) async throws -> URL {
        struct UnavailableMediaError: Error {}
        throw UnavailableMediaError()
    }

    func removeFile(at url: URL) async {}
}

nonisolated struct GitHubUnavailableAvatarImageLoader:
    GitLabAvatarImageLoading,
    Sendable
{
    func image(
        at url: URL,
        targetPixelWidth: Int
    ) async throws -> GitLabMarkdownDecodedImage {
        struct UnavailableAvatarError: Error {}
        throw UnavailableAvatarError()
    }
}

/// GitHub implementation of `GitProvider`. The spike serves the
/// read-only horizon — projects, repositories, files, commits,
/// issues with comments and Actions runs/jobs/logs — plus pull
/// request writes (approve, merge, comments) through the adapters; the remaining capabilities are stubs that
/// surface a "not available" error, keeping the seam intact without
/// pretending the features work.
nonisolated struct GitHubProvider: GitProvider {
    static let manifest = ProviderManifest(
        id: "github",
        displayName: "GitHub",
        trademarkHolder: "GitHub, Inc.",
        horizons: [
            .repository,
            .commits,
            .issues,
            .issueWrite,
            .mergeRequests,
            .mergeRequestWrite,
            .mergeRequestApprovals,
            .pipelines,
            .pipelineActions,
            .pipelineTracking,
            .homePipelines,
            .todos,
            .homeIssues,
            .homeMergeRequests,
            .search,
            .starring,
            .projectTools,
        ]
    )

    var manifest: ProviderManifest {
        Self.manifest
    }

    let providers: SessionProviders

    init(
        session: GitHubStoredSession,
        appSession: AppSession
    ) {
        let transport = URLSessionGitLabHTTPTransport()

        // SPIKE: GitHub rides the GitLab session envelope, so the
        // GitLab refresh coordinator is reused untouched — its
        // ConfiguredTokenExchanger talks GitHub's refresh grant and
        // the session's stored Client ID. Expiring user tokens are
        // opt-in on the GitHub App: without a refresh token session
        // refresh surfaces `.unavailable` and the client ignores it.
        let refreshCoordinator = GitLabOAuthRefreshCoordinator(
            tokenExchanger: GitHubOAuthTokenClient(
                transport: transport
            ),
            credentialStore: appSession.credentialStore
        )
        // The GitHub session was validated as a GitLabHost-compatible
        // site URL at sign-in, so this cannot fail in practice.
        let accountID = try! GitLabAccountID(
            host: GitLabHost(session.host.siteURL.absoluteString),
            userID: session.user.id
        )
        let refreshAuthorization: @Sendable () async ->
            GitHubAuthorization? = {
                // The store is the source of truth: concurrent
                // requests and stale clients all refresh against the
                // session it holds (the coordinator deduplicates).
                let loadedSession: GitLabStoredSession?
                do {
                    loadedSession = try await appSession
                        .credentialStore
                        .load(for: accountID)
                } catch {
                    return nil
                }
                guard
                    let storedSession = loadedSession,
                    storedSession.providerID
                        == GitHubProvider.manifest.id,
                    storedSession.credentialKind == .oauth,
                    storedSession.canRefreshOAuth
                else {
                    return nil
                }

                do {
                    let refreshed = try await refreshCoordinator
                        .refresh(storedSession)
                    await appSession.synchronizeRefreshedSession(
                        refreshed,
                        for: accountID
                    )
                    guard
                        let refreshedGitHub = try? GitHubStoredSession
                            .spikeInit(from: refreshed)
                    else {
                        return nil
                    }
                    return refreshedGitHub.credential.authorization
                } catch {
                    return nil
                }
            }

        let client = GitHubRESTClient(
            host: session.host,
            authorization:
                session.credential.authorization,
            transport: transport,
            refreshAuthorization: refreshAuthorization
        )
        let resolver = GitHubRepositoryPathResolver(
            client: client
        )

        let jobTraceLoader: any GitLabJobTraceLoading
        if
            let jobTraceStore = appSession.jobTraceStore
                as? any GitLabJobTraceImportStoring
        {
            jobTraceLoader = GitHubJobTraceLoader(
                client: client,
                resolver: resolver,
                downloader: URLSessionGitLabHTTPFileDownloader(),
                store: jobTraceStore
            )
        } else {
            jobTraceLoader = UnavailableGitLabJobTraceLoader()
        }

        let reactionRollups = GitHubReactionRollupStore()

        // Images and avatars live on public third-party hosts
        // (githubusercontent, S3): requests carry no credential.
        let imageRequestPolicy = GitLabMarkdownImageRequestPolicy()
        let markdownImageLoader: any GitLabMarkdownImageLoading
        let markdownMediaLoader: any GitLabMarkdownMediaLoading
        let avatarImageLoader: any GitLabAvatarImageLoading
        if
            let gitLabHost = try? GitLabHost(
                session.host.siteURL.absoluteString
            )
        {
            let accountID = GitLabAccountID(
                host: gitLabHost,
                userID: session.user.id
            )
            markdownImageLoader = GitLabMarkdownImageLoader(
                accountID: accountID,
                requestPolicy: imageRequestPolicy,
                transport: URLSessionGitLabMarkdownImageTransport(
                    requestPolicy: imageRequestPolicy
                )
            )
            markdownMediaLoader = GitLabMarkdownMediaLoader(
                accountID: accountID,
                requestPolicy: imageRequestPolicy
            )
            avatarImageLoader = GitLabAvatarImageLoader(
                accountID: accountID,
                imageLoader: GitLabMarkdownImageLoader(
                    accountID: accountID,
                    requestPolicy: imageRequestPolicy,
                    transport:
                        URLSessionGitLabMarkdownImageTransport(
                            requestPolicy: imageRequestPolicy
                        ),
                    persistentResponseCache:
                        appSession.avatarResponseCache,
                    persistentCachePolicy: .profile,
                    persistentCacheVariant: "avatar",
                    maximumImageCount: 64
                )
            )
        } else {
            markdownImageLoader =
                GitHubUnavailableMarkdownImageLoader()
            markdownMediaLoader =
                GitHubUnavailableMarkdownMediaLoader()
            avatarImageLoader =
                GitHubUnavailableAvatarImageLoader()
        }

        let notificationTodos = GitHubNotificationTodoAdapter(
            client: client
        )

        self.providers = SessionProviders(
            issueLoader: GitHubIssueLoaderAdapter(
                client: client,
                resolver: resolver,
                reactions: reactionRollups
            ),
            mergeRequestLoader: GitHubMergeRequestLoaderAdapter(
                client: client,
                resolver: resolver
            ),
            mergeRequestApprovalService:
                GitHubPullRequestWriteService(
                    client: client,
                    resolver: resolver,
                    currentUserID: session.user.id
                ),
            mergeRequestMergeService:
                GitHubPullRequestWriteService(
                    client: client,
                    resolver: resolver,
                    currentUserID: session.user.id
                ),
            mergeRequestCreationService:
                GitHubUnavailableMergeRequestCreationService(),
            pipelineLoader: GitHubPipelineLoaderAdapter(
                client: client,
                resolver: resolver
            ),
            pipelineActionService: GitHubPipelineActionService(
                client: client,
                resolver: resolver
            ),
            jobTraceLoader: jobTraceLoader,
            discussionLoader: GitHubDiscussionLoaderAdapter(
                client: client,
                resolver: resolver,
                reactions: reactionRollups
            ),
            discussionMutator: GitHubIssueCommentAdapter(
                client: client,
                resolver: resolver
            ),
            reactionService: GitHubReactionService(
                store: reactionRollups,
                client: client,
                resolver: resolver
            ),
            resourceEditService: GitHubIssueEditAdapter(
                client: client,
                resolver: resolver
            ),
            issueStatusService: GitHubIssueStatusAdapter(
                client: client,
                resolver: resolver
            ),
            issueCreationService: GitHubIssueCreationAdapter(
                client: client,
                resolver: resolver
            ),
            mentionService:
                GitHubUnavailableMentionService(),
            searchLoader: GitHubSearchLoader(
                client: client,
                resolver: resolver
            ),
            // Real adapters: the spike's read-only horizon.
            projectLoader: GitHubProjectLoaderAdapter(
                client: client,
                apiBaseURL: client.apiBaseURL,
                resolver: resolver
            ),
            projectStarringService: GitHubProjectStarringAdapter(
                client: client
            ),
            userService: GitHubUserService(
                client: client,
                currentUserID: session.user.id
            ),
            groupLoader: GitHubUnavailableGroupLoader(),
            commitLoader: GitHubCommitLoaderAdapter(
                client: client,
                resolver: resolver
            ),
            projectOverviewLoader:
                GitHubProjectOverviewAdapter(
                    client: client,
                    resolver: resolver
                ),
            repositoryLoader: GitHubRepositoryLoaderAdapter(
                client: client,
                resolver: resolver
            ),
            todoLoader: notificationTodos,
            inboxLoader: GitHubInboxLoaderAdapter(
                todos: notificationTodos
            ),
            homeDashboardLoader:
                GitHubHomeDashboardLoader(
                    client: client,
                    resolver: resolver
                ),
            homePipelinesLoader: GitHubHomePipelinesLoader(
                client: client,
                resolver: resolver
            ),
            // The markdown/diff renderers are provider-neutral
            // document transformers; reuse the GitLab ones.
            markdownRenderer: GitLabMarkdownRenderer(
                rendererVersion: 3
            ),
            markdownImageLoader: markdownImageLoader,
            markdownMediaLoader: markdownMediaLoader,
            avatarImageLoader: avatarImageLoader,
            diffRenderer: GitLabDiffRenderer(),
            pipelineRelay: PipelineRelayDescriptorFactory { route in
                PipelineActivityRelayDescriptor(
                    makeTarget: {
                        // GitHub routes carry the numeric repository
                        // id; the relay matches by owner/name.
                        guard
                            let fullPath = try? await resolver.resolve(
                                repositoryID: route.projectID
                            ),
                            let separator = fullPath.firstIndex(of: "/")
                        else {
                            return nil
                        }
                        return .github(
                            owner: String(fullPath[..<separator]),
                            repo: String(
                                fullPath[
                                    fullPath.index(after: separator)...
                                ]
                            ),
                            runID: route.pipelineID
                        )
                    },
                    webhooks: GitHubWebhookService(client: client)
                )
            }
        )
    }
}
