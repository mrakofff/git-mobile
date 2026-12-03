import Foundation

// Stubs for every vertical the Bitbucket provider does not serve yet.
// Each one throws immediately: no request is ever built or sent. Real
// adapters replace them one by one as the verticals land.

nonisolated enum BitbucketUnavailableService {
    static func unavailable() -> ProviderError {
        .api(.notFound)
    }
}

nonisolated struct BitbucketUnavailableIssueLoader:
    IssueLoading
{
    func loadIssuesPage(
        for mode: GitLabIssueListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> GitLabIssuePage {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadIssuesFirstPage(
        for mode: GitLabIssueListMode,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabIssue>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadProjectIssuesPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabIssue>
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadProjectIssuesFirstPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabIssue>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadIssue(
        at route: GitLabIssueRoute
    ) async throws(ProviderError) -> GitLabIssue {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadIssue(
        at route: GitLabIssueRoute,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabIssue>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableMergeRequestLoader:
    MergeRequestLoading,
    MergeRequestApprovalLoading,
    MergeRequestDiffLoading,
    MergeRequestDiffSummaryLoading
{
    func loadMergeRequestsPage(
        for mode: GitLabMergeRequestListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabMergeRequestPage
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequestsFirstPage(
        for mode: GitLabMergeRequestListMode,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabMergeRequest>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadProjectMergeRequestsPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabMergeRequest>
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadProjectMergeRequestsFirstPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabMergeRequest>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequest(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError) -> GitLabMergeRequest {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequest(
        at route: GitLabMergeRequestRoute,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabMergeRequest>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequestApproval(
        at route: GitLabMergeRequestRoute
    ) async throws(ProviderError)
        -> GitLabMergeRequestApprovalAvailability
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequestDiffsPage(
        at route: GitLabMergeRequestRoute,
        headSHA: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabMergeRequestDiffPage
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequestDiffSummary(
        mergeRequestID: Int
    ) async throws(ProviderError)
        -> GitLabMergeRequestDiffSummaryAvailability
    {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailablePipelineLoader:
    PipelineLoading
{
    func loadMergeRequestPipelinesPage(
        at route: GitLabMergeRequestRoute,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipeline>
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequestPipelinesFirstPage(
        at route: GitLabMergeRequestRoute,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabPipeline>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipeline(
        at route: GitLabPipelineRoute,
        cacheLifetime: GitLabPipelineCacheLifetime,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabPipeline>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelineJobsPage(
        at route: GitLabPipelineRoute,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabPipelineJob>
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelineJobsFirstPage(
        at route: GitLabPipelineRoute,
        cacheLifetime: GitLabPipelineCacheLifetime,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabPipelineJob>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelineTriggerJobsPage(
        at route: GitLabPipelineRoute,
        capability: GitLabPipelineTriggerJobsCapability,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJobsPage
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelineTriggerJobsFirstPage(
        at route: GitLabPipelineRoute,
        capability: GitLabPipelineTriggerJobsCapability,
        cacheLifetime: GitLabPipelineCacheLifetime,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabPipelineTriggerJob>
            ) async -> Void
    ) async throws(ProviderError)
        -> GitLabPipelineTriggerJobsCapability
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelineTestReport(
        at route: GitLabPipelineRoute
    ) async throws(ProviderError)
        -> GitLabPipelineTestReport
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadJob(
        projectID: Int,
        jobID: Int
    ) async throws(ProviderError) -> GitLabPipelineJob {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableReactionService:
    EmojiReactionLoading,
    EmojiReactionMutating
{
    func loadReactionsPage(
        for awardable: GitLabEmojiAwardable,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabEmojiAward>
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadReactionsFirstPage(
        for awardable: GitLabEmojiAwardable,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabEmojiAward>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func addReaction(
        named name: String,
        to awardable: GitLabEmojiAwardable
    ) async throws(ProviderError) -> GitLabEmojiAward {
        throw BitbucketUnavailableService.unavailable()
    }

    func removeReaction(
        awardID: Int,
        from awardable: GitLabEmojiAwardable
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableProjectStarringService:
    ProjectStarringServing
{
    func isStarred(
        _ project: Project
    ) async throws(ProviderError) -> Bool {
        throw BitbucketUnavailableService.unavailable()
    }

    func setStarred(
        _ isStarred: Bool,
        for project: Project
    ) async throws(ProviderError) -> Project {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableUserService:
    UserServing
{
    func loadProfile(
        userID: Int,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabUserProfile>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadStatus(
        userID: Int
    ) async throws(ProviderError) -> GitLabUserStatus {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadGPGKeys(
        userID: Int
    ) async throws(ProviderError) -> [GitLabUserGPGKey] {
        throw BitbucketUnavailableService.unavailable()
    }

    func setFollowed(
        _ isFollowed: Bool,
        userID: Int
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableInboxLoader: InboxLoading {
    func loadInboxItems(
        for filter: GitLabInboxFilter
    ) async throws(ProviderError) -> [GitLabInboxItem] {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableHomePipelinesLoader:
    HomePipelinesLoading
{
    func loadProjects() async throws(ProviderError)
        -> [GitLabHomeProject]
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelines(
        _ endpoint: GitLabAPIRequest<[GitLabPipeline]>
    ) async throws(ProviderError) -> [GitLabPipeline] {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelines(
        projectID: Int,
        perPage: Int
    ) async throws(ProviderError) -> [GitLabPipeline] {
        throw BitbucketUnavailableService.unavailable()
    }
}
