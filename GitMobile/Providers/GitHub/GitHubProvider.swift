import Foundation

// The spike serves the read-only horizon (projects, repositories,
// files, commits) with real adapters; everything outside it gets an
// unavailable stub that reports `.api(.notFound)` on every call.

/// Stub for every capability outside the spike's read-only horizon.
nonisolated struct GitHubUnavailableService {
    static func notFound() -> GitLabSessionClientError {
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
    ) async throws(GitLabSessionClientError)
        -> GitLabIssuePage
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadProjectIssuesPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabIssue>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadIssue(
        at route: GitLabIssueRoute
    ) async throws(GitLabSessionClientError) -> GitLabIssue {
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
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequestPage
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadProjectMergeRequestsPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabMergeRequest>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMergeRequest(
        at route: GitLabMergeRequestRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequest
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMergeRequestApproval(
        at route: GitLabMergeRequestRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequestApprovalAvailability
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMergeRequestDiffsPage(
        at route: GitLabMergeRequestRoute,
        headSHA: String,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequestDiffPage
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMergeRequestDiffSummary(
        mergeRequestID: Int
    ) async throws(GitLabSessionClientError)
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
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequest
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadApprovalSummary(
        at route: GitLabMergeRequestRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequestApprovalSummary
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadApprovalDetails(
        at route: GitLabMergeRequestRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequestApprovalDetailsAvailability
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadApprovalDetails(
        at route: GitLabMergeRequestRoute,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<
                    GitLabMergeRequestApprovalDetailsAvailability
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadApprovalRule(
        at route: GitLabMergeRequestRoute,
        ruleID: Int
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequestApprovalRule
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMembersPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<
            GitLabProjectMember
        >
    {
        throw GitHubUnavailableService.notFound()
    }

    func approve(
        at route: GitLabMergeRequestRoute,
        sha: String
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequestApprovalSummary
    {
        throw GitHubUnavailableService.notFound()
    }

    func unapprove(
        at route: GitLabMergeRequestRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequestApprovalSummary
    {
        throw GitHubUnavailableService.notFound()
    }

    func updateApprovalRule(
        at route: GitLabMergeRequestRoute,
        ruleID: Int,
        replacement:
            GitLabMergeRequestApprovalRuleReplacement
    ) async throws(GitLabSessionClientError)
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
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequestMergePreflight
    {
        throw GitHubUnavailableService.notFound()
    }

    func merge(
        at route: GitLabMergeRequestRoute,
        sha: String,
        action:
            GitLabMergeRequestMergeAction
    ) async throws(GitLabSessionClientError)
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
        GitLabSessionClientError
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
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabPipeline>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMergeRequestPipelinesFirstPage(
        at route: GitLabMergeRequestRoute,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<
                    GitLabPipeline
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipeline(
        at route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<
                    GitLabPipeline
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelineJobsPage(
        at route: GitLabPipelineRoute,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabPipelineJob>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelineJobsFirstPage(
        at route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<
                    GitLabPipelineJob
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelineTriggerJobsPage(
        at route: GitLabPipelineRoute,
        capability:
            GitLabPipelineTriggerJobsCapability,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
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
            GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<
                    GitLabPipelineTriggerJob
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError)
        -> GitLabPipelineTriggerJobsCapability
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelineTestReport(
        at route: GitLabPipelineRoute
    ) async throws(GitLabSessionClientError)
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
    ) async throws(GitLabSessionClientError)
        -> GitLabPipeline
    {
        throw GitHubUnavailableService.notFound()
    }

    func cancelPipeline(
        at route: GitLabPipelineRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabPipeline
    {
        throw GitHubUnavailableService.notFound()
    }

    func retryJob(
        at route: GitLabJobRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabPipelineJob
    {
        throw GitHubUnavailableService.notFound()
    }

    func cancelJob(
        at route: GitLabJobRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabPipelineJob
    {
        throw GitHubUnavailableService.notFound()
    }

    func playJob(
        at route: GitLabJobRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabPipelineJob
    {
        throw GitHubUnavailableService.notFound()
    }

    func playTriggerJob(
        at route: GitLabJobRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabPipelineTriggerJob
    {
        throw GitHubUnavailableService.notFound()
    }

    func createMergeRequestPipeline(
        at route: GitLabMergeRequestRoute
    ) async throws(GitLabSessionClientError)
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
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabDiscussion>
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
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<
            GitLabEmojiAward
        >
    {
        throw GitHubUnavailableService.notFound()
    }

    func addReaction(
        named name: String,
        to awardable: GitLabEmojiAwardable
    ) async throws(GitLabSessionClientError)
        -> GitLabEmojiAward
    {
        throw GitHubUnavailableService.notFound()
    }

    func removeReaction(
        awardID: Int,
        from awardable:
            GitLabEmojiAwardable
    ) async throws(GitLabSessionClientError) {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailableIssueStatusService:
    GitLabIssueStatusServing,
    Sendable
{
    func loadStatus(
        at route: GitLabIssueRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabIssueStatusAvailability
    {
        throw GitHubUnavailableService.notFound()
    }

    func refreshStatus(
        projectPath: String,
        issueIID: Int
    ) async throws(GitLabSessionClientError)
        -> GitLabIssueStatusAvailability
    {
        throw GitHubUnavailableService.notFound()
    }

    func updateStatus(
        from baseline:
            GitLabIssueStatusSnapshot,
        to selectedStatus:
            GitLabIssueWorkItemStatus
    ) async throws(GitLabSessionClientError)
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
    ) async throws(GitLabSessionClientError)
        -> Project
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadProjectsPage(
        search: String?,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<Project>
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadProjectsFirstPage(
        search: String?,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<
                    Project
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadLabelsPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<
            GitLabProjectLabel
        >
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadLabelsFirstPage(
        projectID: Int,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<
                    GitLabProjectLabel
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadMembersPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<
            GitLabProjectMember
        >
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadMembersFirstPage(
        projectID: Int,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<
                    GitLabProjectMember
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw GitHubUnavailableService.notFound()
    }

    func createIssue(
        _ input: GitLabIssueCreationInput
    ) async throws(GitLabSessionClientError)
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
    ) async throws(GitLabSessionClientError)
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
    ) async throws(GitLabSessionClientError)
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
    ) async throws(GitLabSessionClientError)
        -> GitLabResourceEditResult
    {
        throw GitHubUnavailableService.notFound()
    }

    func update(
        _ target: GitLabResourceEditTarget,
        changes: GitLabResourceEditChanges
    ) async throws(GitLabSessionClientError)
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
    ) async throws(GitLabSessionClientError) -> Bool {
        throw GitHubUnavailableService.notFound()
    }

    func setStarred(
        _ isStarred: Bool,
        for project: Project
    ) async throws(GitLabSessionClientError)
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
        refreshBehavior: GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<GitLabUserProfile>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw GitHubUnavailableService.notFound()
    }

    func loadStatus(
        userID: Int
    ) async throws(GitLabSessionClientError)
        -> GitLabUserStatus
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadGPGKeys(
        userID: Int
    ) async throws(GitLabSessionClientError)
        -> [GitLabUserGPGKey]
    {
        throw GitHubUnavailableService.notFound()
    }

    func setFollowed(
        _ isFollowed: Bool,
        userID: Int
    ) async throws(GitLabSessionClientError) {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailableProjectOverviewLoader:
    GitLabProjectOverviewLoading,
    Sendable
{
    func loadLanguages(
        projectID: Int
    ) async throws(GitLabSessionClientError)
        -> [GitLabProjectLanguage]
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadOpenMergeRequestCount(
        projectID: Int
    ) async throws(GitLabSessionClientError)
        -> Int?
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadBranchCount(
        projectID: Int
    ) async throws(GitLabSessionClientError)
        -> Int?
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadReleaseCount(
        projectID: Int
    ) async throws(GitLabSessionClientError)
        -> Int?
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadLatestPipeline(
        projectID: Int
    ) async throws(GitLabSessionClientError)
        -> GitLabPipeline?
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelinesPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabPipeline>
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
    ) async throws(GitLabSessionClientError)
        -> GitLabTodoPage
    {
        throw GitHubUnavailableService.notFound()
    }

    func markDone(
        id: Int
    ) async throws(GitLabSessionClientError) -> GitLabTodo {
        throw GitHubUnavailableService.notFound()
    }

    func markAllDone()
        async throws(GitLabSessionClientError) {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated struct GitHubUnavailableInboxLoader:
    GitLabInboxLoading,
    Sendable
{
    func loadInboxItems(
        for filter: GitLabInboxFilter
    ) async throws(GitLabSessionClientError)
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
        refreshBehavior: GitLabCacheRefreshBehavior,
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
        GitLabSessionClientError
    ) -> [GitLabHomeProject] {
        throw GitHubUnavailableService.notFound()
    }

    func loadPipelines(
        _ endpoint: GitLabAPIRequest<[GitLabPipeline]>
    ) async throws(GitLabSessionClientError)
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
