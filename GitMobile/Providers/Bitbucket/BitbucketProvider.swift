import Foundation

/// Bitbucket Cloud implementation of `GitProvider`. Projects, the
/// repository (tree, files, branches, tags) and commit history are
/// real; every other vertical is an unavailable stub that fails
/// without touching the network, and the manifest declares only the
/// horizons that are real, so the shell hides the other entry points
/// instead of leading into stub errors. Real adapters replace the
/// stubs, and add their horizon, one vertical at a time.
nonisolated struct BitbucketProvider: GitProvider {
    static let manifest = ProviderManifest(
        id: "bitbucket",
        displayName: "Bitbucket",
        trademarkHolder: "Atlassian Pty Ltd",
        horizons: [.repository, .commits]
    )

    var manifest: ProviderManifest {
        Self.manifest
    }

    let providers: SessionProviders

    init(session: BitbucketStoredSession) {
        let mergeRequests = BitbucketUnavailableMergeRequestLoader()
        let reactions = BitbucketUnavailableReactionService()
        let client = BitbucketRESTClient(
            authorization: session.authorization,
            transport: URLSessionHTTPTransport()
        )
        let resolver = BitbucketRepositoryPathResolver()
        let defaultBranches = BitbucketDefaultBranchCache()
        let projects = BitbucketProjectLoaderAdapter(
            client: client,
            resolver: resolver,
            workspaceCache: BitbucketWorkspaceCache()
        )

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
            commitLoader: BitbucketCommitLoaderAdapter(
                client: client,
                resolver: resolver,
                defaultBranches: defaultBranches
            ),
            projectOverviewLoader:
                BitbucketProjectOverviewLoaderAdapter(
                    client: client,
                    resolver: resolver
                ),
            repositoryLoader: BitbucketRepositoryLoaderAdapter(
                client: client,
                resolver: resolver,
                defaultBranches: defaultBranches
            ),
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
