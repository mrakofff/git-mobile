import Foundation

/// Identity of a git hosting provider the app can sign into.
nonisolated struct ProviderManifest: Sendable, Equatable {
    let id: String
    let displayName: String

    init(id: String, displayName: String) {
        self.id = id
        self.displayName = displayName
    }
}

/// Session-scoped capabilities a signed-in git provider serves.
/// Each property is an existing feature loading/serving or rendering
/// protocol, so models keep depending on capabilities instead of
/// concrete Live types.
nonisolated struct SessionProviders: Sendable {
    let issueLoader: any GitLabIssueLoading
    let mergeRequestLoader:
        any GitLabMergeRequestLoading
            & GitLabMergeRequestApprovalLoading
            & GitLabMergeRequestDiffLoading
            & GitLabMergeRequestDiffSummaryLoading
    let mergeRequestApprovalService:
        any GitLabMergeRequestApprovalServing
    let mergeRequestMergeService:
        any GitLabMergeRequestMergeServing
    let mergeRequestCreationService:
        any GitLabMergeRequestCreationServing
    let pipelineLoader: any GitLabPipelineLoading
    let pipelineActionService: any GitLabPipelineActionServing
    let jobTraceLoader: any GitLabJobTraceLoading
    let discussionLoader: any GitLabDiscussionLoading
    let discussionMutator: any GitLabDiscussionMutating
    let reactionService:
        any GitLabEmojiReactionLoading
            & GitLabEmojiReactionMutating
    let resourceEditService: any GitLabResourceEditing
    let issueStatusService: any GitLabIssueStatusServing
    let issueCreationService: any GitLabIssueCreationServing
    let mentionService: any GitLabMentionSearching
    let searchLoader: any GitLabSearchLoading
    let projectLoader:
        any GitLabProjectLoading & GitLabProjectResolving
    let projectStarringService:
        any GitLabProjectStarringServing
    let userService: any GitLabUserServing
    let commitLoader: any GitLabCommitLoading
    let projectOverviewLoader: any GitLabProjectOverviewLoading
    let repositoryLoader: any GitLabRepositoryLoading
    let todoLoader: any GitLabTodoLoading & GitLabTodoMutating
    let inboxLoader: any GitLabInboxLoading
    let homeDashboardLoader: any HomeDashboardLoading
    let homePipelinesLoader: any GitLabHomePipelinesLoading
    let markdownRenderer: any GitLabMarkdownRendering
    let markdownImageLoader: any GitLabMarkdownImageLoading
    let markdownMediaLoader: any GitLabMarkdownMediaLoading
    let avatarImageLoader: any GitLabAvatarImageLoading
    let diffRenderer: any GitLabDiffRendering

    init(
        issueLoader: any GitLabIssueLoading,
        mergeRequestLoader: any
            GitLabMergeRequestLoading
            & GitLabMergeRequestApprovalLoading
            & GitLabMergeRequestDiffLoading
            & GitLabMergeRequestDiffSummaryLoading,
        mergeRequestApprovalService: any
            GitLabMergeRequestApprovalServing,
        mergeRequestMergeService: any
            GitLabMergeRequestMergeServing,
        mergeRequestCreationService: any
            GitLabMergeRequestCreationServing,
        pipelineLoader: any GitLabPipelineLoading,
        pipelineActionService: any
            GitLabPipelineActionServing,
        jobTraceLoader: any GitLabJobTraceLoading,
        discussionLoader: any GitLabDiscussionLoading,
        discussionMutator: any GitLabDiscussionMutating,
        reactionService: any
            GitLabEmojiReactionLoading
            & GitLabEmojiReactionMutating,
        resourceEditService: any GitLabResourceEditing,
        issueStatusService: any GitLabIssueStatusServing,
        issueCreationService: any GitLabIssueCreationServing,
        mentionService: any GitLabMentionSearching,
        searchLoader: any GitLabSearchLoading,
        projectLoader: any GitLabProjectLoading
            & GitLabProjectResolving,
        projectStarringService: any
            GitLabProjectStarringServing,
        userService: any GitLabUserServing,
        commitLoader: any GitLabCommitLoading,
        projectOverviewLoader: any
            GitLabProjectOverviewLoading,
        repositoryLoader: any GitLabRepositoryLoading,
        todoLoader: any GitLabTodoLoading
            & GitLabTodoMutating,
        inboxLoader: any GitLabInboxLoading,
        homeDashboardLoader: any
            HomeDashboardLoading,
        homePipelinesLoader: any
            GitLabHomePipelinesLoading,
        markdownRenderer: any GitLabMarkdownRendering,
        markdownImageLoader: any
            GitLabMarkdownImageLoading,
        markdownMediaLoader: any
            GitLabMarkdownMediaLoading,
        avatarImageLoader: any GitLabAvatarImageLoading,
        diffRenderer: any GitLabDiffRendering
    ) {
        self.issueLoader = issueLoader
        self.mergeRequestLoader = mergeRequestLoader
        self.mergeRequestApprovalService =
            mergeRequestApprovalService
        self.mergeRequestMergeService =
            mergeRequestMergeService
        self.mergeRequestCreationService =
            mergeRequestCreationService
        self.pipelineLoader = pipelineLoader
        self.pipelineActionService =
            pipelineActionService
        self.jobTraceLoader = jobTraceLoader
        self.discussionLoader = discussionLoader
        self.discussionMutator = discussionMutator
        self.reactionService = reactionService
        self.resourceEditService = resourceEditService
        self.issueStatusService = issueStatusService
        self.issueCreationService = issueCreationService
        self.mentionService = mentionService
        self.searchLoader = searchLoader
        self.projectLoader = projectLoader
        self.projectStarringService =
            projectStarringService
        self.userService = userService
        self.commitLoader = commitLoader
        self.projectOverviewLoader =
            projectOverviewLoader
        self.repositoryLoader = repositoryLoader
        self.todoLoader = todoLoader
        self.inboxLoader = inboxLoader
        self.homeDashboardLoader =
            homeDashboardLoader
        self.homePipelinesLoader =
            homePipelinesLoader
        self.markdownRenderer = markdownRenderer
        self.markdownImageLoader = markdownImageLoader
        self.markdownMediaLoader = markdownMediaLoader
        self.avatarImageLoader = avatarImageLoader
        self.diffRenderer = diffRenderer
    }
}

/// A git hosting provider: builds the session-scoped capabilities
/// for a signed-in session. A future provider (e.g. GitHub)
/// implements this protocol and is wired in at the composition root.
nonisolated protocol GitProvider: Sendable {
    var manifest: ProviderManifest { get }
    var providers: SessionProviders { get }
}
