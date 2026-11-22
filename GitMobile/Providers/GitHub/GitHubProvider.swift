import Foundation

// The spike serves the read-only horizon (projects, repositories,
// files, commits) with real adapters; everything outside it gets an
// unavailable stub that reports `.api(.notFound)` on every call.

/// Stub for every capability outside the spike's read-only horizon.
nonisolated struct GitHubUnavailableService {
    static func notFound() -> ProviderError {
        // SPIKE: capability not wired for GitHub sessions yet.
        .api(.notFound)
    }
}

nonisolated struct GitHubUnavailableIssueLoader:
    GitLabIssueLoading,
    Sendable
{
    func loadIssuesPage(
        for mode: GitLabIssueListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabIssuePage
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadProjectIssuesPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabIssue>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadIssue(
        at route: GitLabIssueRoute
    ) async throws(ProviderError) -> GitLabIssue {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailableMergeRequestLoader:
    GitLabMergeRequestLoading,
    GitLabMergeRequestApprovalLoading,
    GitLabMergeRequestDiffLoading,
    GitLabMergeRequestDiffSummaryLoading,
    Sendable
{
    func loadMergeRequestsPage(
        for mode: GitLabMergeRequestListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabMergeRequestPage
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadProjectMergeRequestsPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabMergeRequest>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMergeRequest(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequest
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMergeRequestApproval(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalAvailability
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMergeRequestDiffsPage(
        at route: GitLabMergeRequestRoute,
        headSHA: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabMergeRequestDiffPage
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMergeRequestDiffSummary(
        mergeRequestID: Int
    ) async throws(ProviderError)
        -> GitLabMergeRequestDiffSummaryAvailability
    {
        throw GitHubUnavailableService.notFound()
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

nonisolated struct GitHubUnavailablePipelineLoader:
    GitLabPipelineLoading,
    Sendable
{
    func loadMergeRequestPipelinesPage(
        at route: GitLabMergeRequestRoute,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipeline>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMergeRequestPipelinesFirstPage(
        at route: GitLabMergeRequestRoute,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabPipeline
                >
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipeline(
        at route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        refreshBehavior:
            CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<
                    GitLabPipeline
                >
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelineJobsPage(
        at route: GitLabPipelineRoute,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipelineJob>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelineJobsFirstPage(
        at route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabPipelineJob
                >
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelineTriggerJobsPage(
        at route: GitLabPipelineRoute,
        capability:
            GitLabPipelineTriggerJobsCapability,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJobsPage
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelineTriggerJobsFirstPage(
        at route: GitLabPipelineRoute,
        capability:
            GitLabPipelineTriggerJobsCapability,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabPipelineTriggerJob
                >
            ) async -> Void
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJobsCapability
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelineTestReport(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipelineTestReport
    {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailablePipelineActionService:
    GitLabPipelineActionServing,
    Sendable
{
    func retryPipeline(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipeline
    {
        throw GitHubUnavailableService.notFound()
    }

    func cancelPipeline(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipeline
    {
        throw GitHubUnavailableService.notFound()
    }

    func retryJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineJob
    {
        throw GitHubUnavailableService.notFound()
    }

    func cancelJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineJob
    {
        throw GitHubUnavailableService.notFound()
    }

    func playJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineJob
    {
        throw GitHubUnavailableService.notFound()
    }

    func playTriggerJob(
        at route: GitLabJobRoute
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJob
    {
        throw GitHubUnavailableService.notFound()
    }

    func createMergeRequestPipeline(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabPipeline
    {
        throw GitHubUnavailableService.notFound()
    }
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

nonisolated struct GitHubUnavailableReactionService:
    GitLabEmojiReactionLoading,
    GitLabEmojiReactionMutating,
    Sendable
{
    func loadReactionsPage(
        for awardable: GitLabEmojiAwardable,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabEmojiAward
        >
    {
        throw GitHubUnavailableService.notFound()
    }

    func addReaction(
        named name: String,
        to awardable: GitLabEmojiAwardable
    ) async throws(ProviderError)
        -> GitLabEmojiAward
    {
        throw GitHubUnavailableService.notFound()
    }

    func removeReaction(
        awardID: Int,
        from awardable:
            GitLabEmojiAwardable
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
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

nonisolated struct GitHubUnavailableProjectStarringService:
    ProjectStarringServing,
    Sendable
{
    func isStarred(
        _ project: Project
    ) async throws(ProviderError) -> Bool {
        throw GitHubUnavailableService.notFound()
    }

    func setStarred(
        _ isStarred: Bool,
        for project: Project
    ) async throws(ProviderError)
        -> Project
    {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailableUserService:
    GitLabUserServing,
    Sendable
{
    func loadProfile(
        userID: Int,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabUserProfile>
            ) async -> Void
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadStatus(
        userID: Int
    ) async throws(ProviderError)
        -> GitLabUserStatus
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadGPGKeys(
        userID: Int
    ) async throws(ProviderError)
        -> [GitLabUserGPGKey]
    {
        throw GitHubUnavailableService.notFound()
    }

    func setFollowed(
        _ isFollowed: Bool,
        userID: Int
    ) async throws(ProviderError) {
        throw GitHubUnavailableService.notFound()
    }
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

nonisolated struct GitHubUnavailableProjectOverviewLoader:
    GitLabProjectOverviewLoading,
    Sendable
{
    func loadLanguages(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabProjectLanguage]
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadOpenMergeRequestCount(
        projectID: Int
    ) async throws(ProviderError)
        -> Int?
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadBranchCount(
        projectID: Int
    ) async throws(ProviderError)
        -> Int?
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadReleaseCount(
        projectID: Int
    ) async throws(ProviderError)
        -> Int?
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadLatestPipeline(
        projectID: Int
    ) async throws(ProviderError)
        -> GitLabPipeline?
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelinesPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipeline>
    {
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

nonisolated struct GitHubUnavailableInboxLoader:
    GitLabInboxLoading,
    Sendable
{
    func loadInboxItems(
        for filter: GitLabInboxFilter
    ) async throws(ProviderError)
        -> [GitLabInboxItem]
    {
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

nonisolated struct GitHubUnavailableHomePipelinesLoader:
    GitLabHomePipelinesLoading,
    Sendable
{
    func loadProjects() async throws(
        ProviderError
    ) -> [GitLabHomeProject] {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelines(
        _ endpoint: GitLabAPIRequest<[GitLabPipeline]>
    ) async throws(ProviderError)
        -> [GitLabPipeline]
    {
        throw GitHubUnavailableService.notFound()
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
/// read-only horizon — projects, repositories, files and commits —
/// through the adapters; the remaining capabilities are stubs that
/// surface a "not available" error, keeping the seam intact without
/// pretending the features work.
nonisolated struct GitHubProvider: GitProvider {
    static let manifest = ProviderManifest(
        id: "github",
        displayName: "GitHub",
        trademarkHolder: "GitHub, Inc.",
        horizons: [.repository, .commits]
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
        let client = GitHubRESTClient(
            host: session.host,
            authorization:
                session.credential.authorization,
            transport: transport
        )
        let resolver = GitHubRepositoryPathResolver(
            client: client
        )

        self.providers = SessionProviders(
            issueLoader: GitHubUnavailableIssueLoader(),
            mergeRequestLoader:
                GitHubUnavailableMergeRequestLoader(),
            mergeRequestApprovalService:
                GitHubUnavailableMergeRequestApprovalService(),
            mergeRequestMergeService:
                GitHubUnavailableMergeRequestMergeService(),
            mergeRequestCreationService:
                GitHubUnavailableMergeRequestCreationService(),
            pipelineLoader: GitHubUnavailablePipelineLoader(),
            pipelineActionService:
                GitHubUnavailablePipelineActionService(),
            // SPIKE: pipelines are outside the read-only horizon;
            // the unavailable trace loader keeps the pipeline UI
            // handing out its "not available" presentation.
            jobTraceLoader:
                UnavailableGitLabJobTraceLoader(),
            discussionLoader:
                GitHubUnavailableDiscussionService(),
            discussionMutator:
                GitHubUnavailableDiscussionService(),
            reactionService:
                GitHubUnavailableReactionService(),
            resourceEditService:
                GitHubUnavailableResourceEditService(),
            issueStatusService:
                GitHubUnavailableIssueStatusService(),
            issueCreationService:
                GitHubUnavailableIssueCreationService(),
            mentionService:
                GitHubUnavailableMentionService(),
            searchLoader: GitHubUnavailableSearchLoader(),
            // Real adapters: the spike's read-only horizon.
            projectLoader: GitHubProjectLoaderAdapter(
                client: client,
                apiBaseURL: client.apiBaseURL,
                resolver: resolver
            ),
            projectStarringService:
                GitHubUnavailableProjectStarringService(),
            userService: GitHubUnavailableUserService(),
            groupLoader: GitHubUnavailableGroupLoader(),
            commitLoader: GitHubCommitLoaderAdapter(
                client: client,
                resolver: resolver
            ),
            projectOverviewLoader:
                GitHubUnavailableProjectOverviewLoader(),
            repositoryLoader: GitHubRepositoryLoaderAdapter(
                client: client,
                resolver: resolver
            ),
            todoLoader: GitHubUnavailableTodoLoader(),
            inboxLoader: GitHubUnavailableInboxLoader(),
            homeDashboardLoader:
                GitHubUnavailableHomeDashboardLoader(),
            homePipelinesLoader:
                GitHubUnavailableHomePipelinesLoader(),
            // The markdown/diff renderers are provider-neutral
            // document transformers; reuse the GitLab ones.
            markdownRenderer: GitLabMarkdownRenderer(
                rendererVersion: 3
            ),
            markdownImageLoader:
                GitHubUnavailableMarkdownImageLoader(),
            markdownMediaLoader:
                GitHubUnavailableMarkdownMediaLoader(),
            avatarImageLoader:
                GitHubUnavailableAvatarImageLoader(),
            diffRenderer: GitLabDiffRenderer()
        )
    }
}
