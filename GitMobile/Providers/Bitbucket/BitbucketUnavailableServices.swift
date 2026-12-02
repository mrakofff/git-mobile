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
    GitLabIssueLoading
{
    func loadIssuesPage(
        for mode: GitLabIssueListMode,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError) -> GitLabIssuePage {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadIssuesFirstPage(
        for mode: GitLabIssueListMode,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<GitLabIssue>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadProjectIssuesPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabIssue>
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadProjectIssuesFirstPage(
        projectID: Int,
        state: GitLabProjectIssueState,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<GitLabIssue>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadIssue(
        at route: GitLabIssueRoute
    ) async throws(GitLabSessionClientError) -> GitLabIssue {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadIssue(
        at route: GitLabIssueRoute,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<GitLabIssue>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableMergeRequestLoader:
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
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequestsFirstPage(
        for mode: GitLabMergeRequestListMode,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<GitLabMergeRequest>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadProjectMergeRequestsPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabMergeRequest>
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadProjectMergeRequestsFirstPage(
        projectID: Int,
        state: GitLabProjectMergeRequestState,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<GitLabMergeRequest>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequest(
        at route: GitLabMergeRequestRoute
    ) async throws(GitLabSessionClientError) -> GitLabMergeRequest {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequest(
        at route: GitLabMergeRequestRoute,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<GitLabMergeRequest>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequestApproval(
        at route: GitLabMergeRequestRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequestApprovalAvailability
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequestDiffsPage(
        at route: GitLabMergeRequestRoute,
        headSHA: String,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequestDiffPage
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequestDiffSummary(
        mergeRequestID: Int
    ) async throws(GitLabSessionClientError)
        -> GitLabMergeRequestDiffSummaryAvailability
    {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailablePipelineLoader:
    GitLabPipelineLoading
{
    func loadMergeRequestPipelinesPage(
        at route: GitLabMergeRequestRoute,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabPipeline>
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadMergeRequestPipelinesFirstPage(
        at route: GitLabMergeRequestRoute,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<GitLabPipeline>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw BitbucketUnavailableService.unavailable()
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
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelineJobsPage(
        at route: GitLabPipelineRoute,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabPipelineJob>
    {
        throw BitbucketUnavailableService.unavailable()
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
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelineTriggerJobsPage(
        at route: GitLabPipelineRoute,
        capability: GitLabPipelineTriggerJobsCapability,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabPipelineTriggerJobsPage
    {
        throw BitbucketUnavailableService.unavailable()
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
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelineTestReport(
        at route: GitLabPipelineRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabPipelineTestReport
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadJob(
        projectID: Int,
        jobID: Int
    ) async throws(GitLabSessionClientError) -> GitLabPipelineJob {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableReactionService:
    GitLabEmojiReactionLoading,
    GitLabEmojiReactionMutating
{
    func loadReactionsPage(
        for awardable: GitLabEmojiAwardable,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabEmojiAward>
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadReactionsFirstPage(
        for awardable: GitLabEmojiAwardable,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<GitLabEmojiAward>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func addReaction(
        named name: String,
        to awardable: GitLabEmojiAwardable
    ) async throws(GitLabSessionClientError) -> GitLabEmojiAward {
        throw BitbucketUnavailableService.unavailable()
    }

    func removeReaction(
        awardID: Int,
        from awardable: GitLabEmojiAwardable
    ) async throws(GitLabSessionClientError) {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableProjectLoader:
    ProjectLoading,
    ProjectResolving
{
    func loadProjectsPage(
        for mode: GitLabProjectListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<Project> {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadProjectsFirstPage(
        for mode: GitLabProjectListMode,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<Project>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadProject(
        pathWithNamespace: String
    ) async throws(ProviderError) -> Project {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadProject(
        pathWithNamespace: String,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<Project>
            ) async -> Void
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
    GitLabUserServing
{
    func loadProfile(
        userID: Int,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<GitLabUserProfile>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadStatus(
        userID: Int
    ) async throws(GitLabSessionClientError) -> GitLabUserStatus {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadGPGKeys(
        userID: Int
    ) async throws(GitLabSessionClientError) -> [GitLabUserGPGKey] {
        throw BitbucketUnavailableService.unavailable()
    }

    func setFollowed(
        _ isFollowed: Bool,
        userID: Int
    ) async throws(GitLabSessionClientError) {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableCommitLoader: CommitLoading {
    func loadCommitsPage(
        projectID: Int,
        refName: String?,
        path: String?,
        all: Bool,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<Commit> {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadCommitsFirstPage(
        projectID: Int,
        refName: String?,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<Commit>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadCommitDiff(
        at route: CommitDiffRoute
    ) async throws(ProviderError) -> [GitLabDiffFile] {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadCommitDiff(
        at route: CommitDiffRoute,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<[GitLabDiffFile]>
            ) async -> Void
    ) async throws(ProviderError) {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableProjectOverviewLoader:
    GitLabProjectOverviewLoading
{
    func loadLanguages(
        projectID: Int
    ) async throws(ProviderError) -> [GitLabProjectLanguage] {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadOpenMergeRequestCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadBranchCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadTagCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadOpenIssueCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadLatestPipeline(
        projectID: Int
    ) async throws(ProviderError) -> GitLabPipeline? {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelinesPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<GitLabPipeline> {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableRepositoryLoader:
    RepositoryLoading
{
    func loadTreePage(
        projectID: Int,
        ref: String,
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<RepositoryEntry> {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadBranchesPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<RepositoryBranch> {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadBranch(
        projectID: Int,
        name: String
    ) async throws(ProviderError) -> RepositoryBranch {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadTagsPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<RepositoryTag> {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadSearchPage(
        projectID: Int,
        ref: String,
        query: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<RepositorySearchResult>
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadBlame(
        projectID: Int,
        ref: String,
        path: String
    ) async throws(ProviderError) -> [BlameRange] {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadSource(
        at route: RepositoryFileRoute
    ) async throws(GitLabRepositorySourceLoadError)
        -> GitLabSourceDocument
    {
        throw .session(BitbucketUnavailableService.unavailable())
    }

    func deleteFile(
        projectID: Int,
        ref: String,
        path: String,
        commitMessage: String
    ) async throws(ProviderError) -> RepositoryFileCommitResponse {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableInboxLoader: GitLabInboxLoading {
    func loadInboxItems(
        for filter: GitLabInboxFilter
    ) async throws(GitLabSessionClientError) -> [GitLabInboxItem] {
        throw BitbucketUnavailableService.unavailable()
    }
}

nonisolated struct BitbucketUnavailableHomePipelinesLoader:
    GitLabHomePipelinesLoading
{
    func loadProjects() async throws(GitLabSessionClientError)
        -> [GitLabHomeProject]
    {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelines(
        _ endpoint: GitLabAPIRequest<[GitLabPipeline]>
    ) async throws(GitLabSessionClientError) -> [GitLabPipeline] {
        throw BitbucketUnavailableService.unavailable()
    }

    func loadPipelines(
        projectID: Int,
        perPage: Int
    ) async throws(GitLabSessionClientError) -> [GitLabPipeline] {
        throw BitbucketUnavailableService.unavailable()
    }
}
