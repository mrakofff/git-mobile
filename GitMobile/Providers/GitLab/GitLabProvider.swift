import Foundation

/// GitLab implementation of `GitProvider`. Owns the assembly of the
/// session client and every Live loader/service/renderer a signed-in
/// GitLab session serves — the code moved verbatim from the shell's
/// hand-rolled DI so the app has a single provider seam.
nonisolated struct GitLabProvider: GitProvider {
    static let manifest = ProviderManifest(
        id: "gitlab",
        displayName: "GitLab",
        trademarkHolder: "GitLab Inc."
    )

    var manifest: ProviderManifest {
        Self.manifest
    }

    let providers: SessionProviders

    init(
        session: GitLabStoredSession,
        appSession: AppSession,
        todoNotificationManager:
            GitLabTodoNotificationManager
    ) {
        let accountID = GitLabAccountID(session: session)

        let transport = URLSessionGitLabHTTPTransport()
        let client = GitLabSessionClient(
            session: session,
            transport: transport,
            tokenExchanger: GitLabOAuthTokenClient(
                transport: transport
            ),
            credentialStore: appSession.credentialStore,
            responseCache: appSession.responseCache,
            sessionDidRefresh: { refreshedSession in
                await appSession.synchronizeRefreshedSession(
                    refreshedSession,
                    for: accountID
                )
            }
        )
        let issueLoader = LiveGitLabIssueLoader(
            client: client
        )
        let mergeRequestLoader =
            LiveGitLabMergeRequestLoader(
                client: client
            )
        let pipelineLoader =
            LiveGitLabPipelineLoader(
                client: client
            )
        let projectLoader = LiveGitLabProjectLoader(
            client: client
        )
        let discussionLoader =
            LiveGitLabDiscussionService(
                client: client
            )
        let searchLoader = LiveGitLabSearchLoader(
            client: client
        )
        let todoService = LiveGitLabTodoLoader(
            client: client
        )
        let jobTraceLoader: any GitLabJobTraceLoading
        if
            let jobTraceStore =
                appSession.jobTraceStore
                as? any
                    GitLabJobTraceImportStoring
        {
            jobTraceLoader =
                LiveGitLabJobTraceLoader(
                    session: client,
                    store: jobTraceStore
                )
        } else {
            jobTraceLoader =
                UnavailableGitLabJobTraceLoader()
        }
        let imageRequestPolicy =
            GitLabMarkdownImageRequestPolicy(
                host: session.host,
                authorization:
                    session.credential
                        .authorization
            )
        let imageTransport =
            URLSessionGitLabMarkdownImageTransport(
                requestPolicy: imageRequestPolicy
            )
        let avatarBackingLoader =
            GitLabMarkdownImageLoader(
                accountID: accountID,
                requestPolicy: imageRequestPolicy,
                transport: imageTransport,
                persistentResponseCache:
                    appSession.avatarResponseCache,
                persistentCachePolicy: .profile,
                persistentCacheVariant: "avatar",
                maximumImageCount: 64
            )

        self.providers = SessionProviders(
            issueLoader: issueLoader,
            mergeRequestLoader: mergeRequestLoader,
            mergeRequestApprovalService:
                LiveGitLabMergeRequestApprovalService(
                    client: client
                ),
            mergeRequestMergeService:
                LiveGitLabMergeRequestMergeService(
                    client: client
                ),
            mergeRequestCreationService:
                LiveGitLabMergeRequestCreationService(
                    client: client
                ),
            pipelineLoader: pipelineLoader,
            pipelineActionService:
                LiveGitLabPipelineActionService(
                    client: client
                ),
            jobTraceLoader: jobTraceLoader,
            discussionLoader: discussionLoader,
            discussionMutator: discussionLoader,
            reactionService:
                LiveGitLabEmojiReactionService(
                    client: client
                ),
            resourceEditService:
                LiveGitLabResourceEditService(
                    client: client
                ),
            issueStatusService:
                LiveGitLabIssueStatusService(
                    client: client,
                    apiAccess:
                        session.apiAccess
                ),
            issueCreationService:
                LiveGitLabIssueCreationService(
                    client: client
                ),
            mentionService:
                LiveGitLabMentionService(
                    client: client
                ),
            searchLoader: searchLoader,
            projectLoader: GitLabProjectLoaderAdapter(
                loader: projectLoader
            ),
            projectStarringService:
                GitLabProjectStarringAdapter(
                    service:
                        LiveGitLabProjectStarringService(
                            client: client
                        )
                ),
            userService: LiveGitLabUserService(
                client: client
            ),
            groupLoader: LiveGitLabGroupLoader(
                client: client
            ),
            commitLoader: GitLabCommitLoaderAdapter(
                loader: LiveGitLabCommitLoader(
                    client: client
                )
            ),
            projectOverviewLoader:
                LiveGitLabProjectOverviewLoader(
                    client: client
                ),
            repositoryLoader:
                GitLabRepositoryLoaderAdapter(
                    loader:
                        LiveGitLabRepositoryLoader(
                            client: client
                        )
                ),
            todoLoader: todoService,
            inboxLoader: LiveGitLabInboxLoader(
                client: client
            ),
            homeDashboardLoader:
                LiveHomeDashboardLoader(
                    client: client
                ),
            homePipelinesLoader:
                LiveGitLabHomePipelinesLoader(
                    client: client
                ),
            markdownRenderer: GitLabMarkdownRenderer(
                rendererVersion: 3
            ),
            markdownImageLoader:
                GitLabMarkdownImageLoader(
                    accountID: accountID,
                    requestPolicy: imageRequestPolicy,
                    transport: imageTransport
                ),
            markdownMediaLoader:
                GitLabMarkdownMediaLoader(
                    accountID: accountID,
                    requestPolicy: imageRequestPolicy
                ),
            avatarImageLoader: GitLabAvatarImageLoader(
                accountID: accountID,
                imageLoader: avatarBackingLoader
            ),
            diffRenderer: GitLabDiffRenderer(),
            pipelineRelay: PipelineRelayDescriptorFactory { route in
                PipelineActivityRelayDescriptor(
                    makeTarget: {
                        .gitlab(
                            projectID: route.projectID,
                            pipelineID: route.pipelineID
                        )
                    },
                    webhooks: GitLabWebhookService(
                        client: client,
                        apiBaseURL: session.host.apiBaseURL
                    )
                )
            }
        )
    }
}
