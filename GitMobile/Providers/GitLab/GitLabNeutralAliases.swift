import Foundation

// Back-aliases for the provider-neutral names of the shared seam
// (Core protocols, view-facing helper types, HTTP transport). The
// declarations carry the neutral names; the GitLab layer and older
// call sites keep compiling through these. New code uses the neutral
// names.

typealias GitLabAPIAccess = APIAccess
typealias GitLabAccountID = AccountID
typealias GitLabAvatarImageLoading = AvatarImageLoading
typealias GitLabDiffFile = DiffFile
typealias GitLabDiffRendering = DiffRendering
typealias GitLabDiscussionLoading = DiscussionLoading
typealias GitLabDiscussionMutating = DiscussionMutating
typealias GitLabEmojiReactionLoading = EmojiReactionLoading
typealias GitLabEmojiReactionMutating = EmojiReactionMutating
typealias GitLabGroupLoading = GroupLoading
typealias GitLabHTTPTransport = HTTPTransport
typealias GitLabHomePipelinesLoading = HomePipelinesLoading
typealias GitLabInboxLoading = InboxLoading
typealias GitLabIssueCreationServing = IssueCreationServing
typealias GitLabIssueLoading = IssueLoading
typealias GitLabIssueStatusServing = IssueStatusServing
typealias GitLabJobTraceLoading = JobTraceLoading
typealias GitLabMarkdownImageLoading = MarkdownImageLoading
typealias GitLabMarkdownMediaLoading = MarkdownMediaLoading
typealias GitLabMarkdownRendering = MarkdownRendering
typealias GitLabMarkdownResourceID = MarkdownResourceID
typealias GitLabMentionSearching = MentionSearching
typealias GitLabMergeRequestApprovalLoading = MergeRequestApprovalLoading
typealias GitLabMergeRequestApprovalServing = MergeRequestApprovalServing
typealias GitLabMergeRequestCreationServing = MergeRequestCreationServing
typealias GitLabMergeRequestDiffLoading = MergeRequestDiffLoading
typealias GitLabMergeRequestDiffSummaryLoading = MergeRequestDiffSummaryLoading
typealias GitLabMergeRequestLoading = MergeRequestLoading
typealias GitLabMergeRequestMergeServing = MergeRequestMergeServing
typealias GitLabPipelineActionServing = PipelineActionServing
typealias GitLabPipelineLoading = PipelineLoading
typealias GitLabProjectListMode = ProjectListMode
typealias GitLabProjectOverviewLoading = ProjectOverviewLoading
typealias GitLabRepositorySourceLoadError = RepositorySourceLoadError
typealias GitLabResourceEditing = ResourceEditing
typealias GitLabSearchLoading = SearchLoading
typealias GitLabSourceDocument = SourceDocument
typealias GitLabSourceLanguage = SourceLanguage
typealias GitLabTodoLoading = TodoLoading
typealias GitLabTodoMutating = TodoMutating
typealias GitLabUserServing = UserServing
typealias GitLabUserSummary = UserSummary
typealias URLSessionGitLabHTTPTransport = URLSessionHTTPTransport
