import Foundation

/// Bitbucket Cloud implementation of `GitProvider`. Scaffold only:
/// every vertical is an unavailable stub that fails without touching
/// the network, and the manifest declares no horizons, so the shell
/// hides the feature entry points instead of leading into stub errors.
/// Real adapters replace the stubs, and add their horizon, one
/// vertical at a time.
nonisolated struct BitbucketProvider: GitProvider {
    static let manifest = ProviderManifest(
        id: "bitbucket",
        displayName: "Bitbucket",
        trademarkHolder: "Atlassian Pty Ltd",
        horizons: []
    )

    var manifest: ProviderManifest {
        Self.manifest
    }

    let providers: SessionProviders

    init() {
        let mergeRequests = BitbucketUnavailableMergeRequestLoader()
        let reactions = BitbucketUnavailableReactionService()
        let projects = BitbucketUnavailableProjectLoader()

        // The stubs below that carry a `GitHub` or `GitLab` prefix are
        // provider-neutral "unavailable" implementations (no network).
        self.providers = SessionProviders(
            issueLoader: BitbucketUnavailableIssueLoader(),
            mergeRequestLoader: mergeRequests,
            mergeRequestApprovalService:
                GitHubUnavailableMergeRequestApprovalService(),
            mergeRequestMergeService:
                GitHubUnavailableMergeRequestMergeService(),
            mergeRequestCreationService:
                GitHubUnavailableMergeRequestCreationService(),
            pipelineLoader: BitbucketUnavailablePipelineLoader(),
            pipelineActionService:
                UnavailableGitLabPipelineActionService(),
            jobTraceLoader: UnavailableGitLabJobTraceLoader(),
            discussionLoader: GitHubUnavailableDiscussionService(),
            discussionMutator: GitHubUnavailableDiscussionService(),
            reactionService: reactions,
            resourceEditService:
                GitHubUnavailableResourceEditService(),
            issueStatusService: GitHubUnavailableIssueStatusService(),
            issueCreationService:
                GitHubUnavailableIssueCreationService(),
            mentionService: GitHubUnavailableMentionService(),
            searchLoader: GitHubUnavailableSearchLoader(),
            projectLoader: projects,
            projectStarringService:
                BitbucketUnavailableProjectStarringService(),
            userService: BitbucketUnavailableUserService(),
            groupLoader: GitHubUnavailableGroupLoader(),
            commitLoader: BitbucketUnavailableCommitLoader(),
            projectOverviewLoader:
                BitbucketUnavailableProjectOverviewLoader(),
            repositoryLoader: BitbucketUnavailableRepositoryLoader(),
            todoLoader: GitHubUnavailableTodoLoader(),
            inboxLoader: BitbucketUnavailableInboxLoader(),
            homeDashboardLoader:
                GitHubUnavailableHomeDashboardLoader(),
            homePipelinesLoader:
                BitbucketUnavailableHomePipelinesLoader(),
            markdownRenderer: GitLabMarkdownRenderer(
                rendererVersion: 3
            ),
            markdownImageLoader:
                GitHubUnavailableMarkdownImageLoader(),
            markdownMediaLoader:
                GitHubUnavailableMarkdownMediaLoader(),
            avatarImageLoader: GitHubUnavailableAvatarImageLoader(),
            diffRenderer: GitLabDiffRenderer()
        )
    }
}
