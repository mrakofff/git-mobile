import SwiftUI

nonisolated enum AppTab:
    String,
    CaseIterable,
    Equatable,
    Hashable,
    Sendable
{
    case home
    case inbox
    case search

    static let defaultTab = Self.home

    /// DEBUG-only launch override (`-app_tab_fixture=inbox|search`)
    /// used to screenshot tab surfaces without interaction tools.
    static let debugLaunchTab: Self? = {
        #if DEBUG
        guard
            let argument = ProcessInfo.processInfo.arguments
                .first(where: { $0.hasPrefix("-app_tab_fixture=") }),
            let tab = argument
                .split(separator: "=", maxSplits: 1)
                .last
                .map(String.init)
                .flatMap(AppTab.init(rawValue:))
        else {
            return nil
        }
        return tab
        #else
        return nil
        #endif
    }()

    var title: String {
        switch self {
        case .home:
            "Home"
        case .inbox:
            "Inbox"
        case .search:
            "Search"
        }
    }

    var systemImage: String {
        switch self {
        case .home:
            "house.fill"
        case .inbox:
            "tray.fill"
        case .search:
            "magnifyingglass"
        }
    }
}

struct SignedInShellView: View {
    let session: GitLabStoredSession
    let appSession: AppSession
    let incomingLinkModel:
        GitLabIncomingLinkModel
    let todoNotificationManager:
        GitLabTodoNotificationManager

    private let accountID: GitLabAccountID
    @Environment(GitLabTodoNotificationRouteModel.self)
    private var todoNotificationRouteModel
    @Environment(AppActionRouter.self)
    private var appActionRouter
    @Environment(PipelineActivityTracker.self)
    private var pipelineActivityTracker: PipelineActivityTracker?
    @State private var selectedTab =
        AppTab.debugLaunchTab
            ?? AppTab.defaultTab
    @State private var homeDashboardModel: HomeDashboardModel
    @State private var assignedIssuesModel: AssignedIssuesModel
    @State private var createdIssuesModel: IssuesModel
    @State private var assignedMergeRequestsModel:
        MergeRequestsModel
    @State private var createdMergeRequestsModel:
        MergeRequestsModel
    @State private var reviewRequestsModel:
        MergeRequestsModel
    @State private var projectsModel: ProjectsModel
    @State private var homePipelinesModel:
        HomePipelinesModel
    @State private var homeLayoutModel:
        HomeLayoutModel
    @State private var todosModel: TodosModel
    @State private var todoCatchUpModel:
        TodoCatchUpModel
    @State private var globalSearchModel:
        GitLabGlobalSearchModel
    @State private var inboxModel:
        GitLabInboxModel
    @State private var deepLinkResolutionModel:
        GitLabDeepLinkResolutionModel
    @State private var incomingRoute:
        GitLabNativeRoute?
    private let sessionProviders: SessionProviders

    /// The manifest of the signed-in provider: entry points for
    /// horizons it does not serve are hidden or replaced with the
    /// in-development placeholder.
    private var providerManifest: ProviderManifest {
        KnownProviders.manifest(
            forID: session.providerID
        ) ?? GitLabProvider.manifest
    }

    private var issueLoader: any GitLabIssueLoading {
        sessionProviders.issueLoader
    }

    private var mergeRequestLoader:
        any GitLabMergeRequestLoading
            & GitLabMergeRequestApprovalLoading
            & GitLabMergeRequestDiffLoading
            & GitLabMergeRequestDiffSummaryLoading
    {
        sessionProviders.mergeRequestLoader
    }

    private var mergeRequestApprovalService:
        any GitLabMergeRequestApprovalServing
    {
        sessionProviders.mergeRequestApprovalService
    }

    private var mergeRequestMergeService:
        any GitLabMergeRequestMergeServing
    {
        sessionProviders.mergeRequestMergeService
    }

    private var pipelineLoader:
        any GitLabPipelineLoading
    {
        sessionProviders.pipelineLoader
    }

    private var pipelineActionService:
        any GitLabPipelineActionServing
    {
        sessionProviders.pipelineActionService
    }

    private var jobTraceLoader:
        any GitLabJobTraceLoading
    {
        sessionProviders.jobTraceLoader
    }

    private var discussionLoader:
        any GitLabDiscussionLoading
    {
        sessionProviders.discussionLoader
    }

    private var discussionMutator:
        any GitLabDiscussionMutating
    {
        sessionProviders.discussionMutator
    }

    private var reactionService:
        any GitLabEmojiReactionLoading
            & GitLabEmojiReactionMutating
    {
        sessionProviders.reactionService
    }

    private var resourceEditService:
        any GitLabResourceEditing
    {
        sessionProviders.resourceEditService
    }

    private var issueStatusService:
        any GitLabIssueStatusServing
    {
        sessionProviders.issueStatusService
    }

    private var issueCreationService:
        any GitLabIssueCreationServing
    {
        sessionProviders.issueCreationService
    }

    private var mergeRequestCreationService:
        any GitLabMergeRequestCreationServing
    {
        sessionProviders.mergeRequestCreationService
    }

    private var mentionService:
        any GitLabMentionSearching
    {
        sessionProviders.mentionService
    }

    private var searchLoader: any GitLabSearchLoading {
        sessionProviders.searchLoader
    }

    private var projectLoader:
        any ProjectLoading
            & ProjectResolving
    {
        sessionProviders.projectLoader
    }

    private var projectStarringService:
        any ProjectStarringServing
    {
        sessionProviders.projectStarringService
    }

    private var userService:
        any GitLabUserServing
    {
        sessionProviders.userService
    }

    private var groupLoader:
        any GitLabGroupLoading
    {
        sessionProviders.groupLoader
    }

    private var commitLoader:
        any CommitLoading
    {
        sessionProviders.commitLoader
    }

    private var projectOverviewLoader:
        any GitLabProjectOverviewLoading
    {
        sessionProviders.projectOverviewLoader
    }

    private var repositoryLoader:
        any RepositoryLoading
    {
        sessionProviders.repositoryLoader
    }

    private var markdownRenderer:
        any GitLabMarkdownRendering
    {
        sessionProviders.markdownRenderer
    }

    private var markdownImageLoader:
        any GitLabMarkdownImageLoading
    {
        sessionProviders.markdownImageLoader
    }

    private var markdownMediaLoader:
        any GitLabMarkdownMediaLoading
    {
        sessionProviders.markdownMediaLoader
    }

    private var avatarImageLoader:
        any GitLabAvatarImageLoading
    {
        sessionProviders.avatarImageLoader
    }

    private var diffRenderer:
        any GitLabDiffRendering
    {
        sessionProviders.diffRenderer
    }

    init(
        session: GitLabStoredSession,
        appSession: AppSession,
        incomingLinkModel:
            GitLabIncomingLinkModel,
        todoNotificationManager:
            GitLabTodoNotificationManager
    ) {
        let provider = Self.makeProvider(
            session: session,
            appSession: appSession,
            todoNotificationManager:
                todoNotificationManager
        )
        self.sessionProviders = provider.providers
        self.session = session
        self.appSession = appSession
        self.incomingLinkModel =
            incomingLinkModel
        self.todoNotificationManager =
            todoNotificationManager
        let accountID = GitLabAccountID(session: session)
        self.accountID = accountID
        let providers = provider.providers
        let issueLoader = providers.issueLoader
        let mergeRequestLoader =
            providers.mergeRequestLoader
        let projectLoader = providers.projectLoader
        let todoService = providers.todoLoader

        _homeDashboardModel = State(
            initialValue: HomeDashboardModel(
                loader: providers.homeDashboardLoader
            )
        )
        _assignedIssuesModel = State(
            initialValue: AssignedIssuesModel(
                loader: issueLoader
            )
        )
        _createdIssuesModel = State(
            initialValue: IssuesModel(
                mode: .created,
                loader: issueLoader
            )
        )
        _assignedMergeRequestsModel = State(
            initialValue: MergeRequestsModel(
                mode: .assigned,
                loader: mergeRequestLoader
            )
        )
        _createdMergeRequestsModel = State(
            initialValue: MergeRequestsModel(
                mode: .created,
                loader: mergeRequestLoader
            )
        )
        _reviewRequestsModel = State(
            initialValue: MergeRequestsModel(
                mode: .reviewRequested,
                loader: mergeRequestLoader
            )
        )
        _projectsModel = State(
            initialValue: ProjectsModel(
                mode: .recent,
                loader: projectLoader
            )
        )
        _homePipelinesModel = State(
            initialValue: HomePipelinesModel(
                loader: providers.homePipelinesLoader,
                accountID: accountID,
                isAccountCurrent: {
                    appSession.activeAccountID
                        == accountID
                }
            )
        )
        _homeLayoutModel = State(
            initialValue: HomeLayoutModel(
                accountID: accountID
            )
        )
        let todosModel = TodosModel(
            loader: todoService,
            mutator: todoService,
            apiAccess: session.apiAccess,
            todosDidLoad: {
                todos in
                todoNotificationManager
                    .observe(
                        todos: todos,
                        for: accountID
                    )
            }
        )
        _todosModel = State(
            initialValue: todosModel
        )
        _todoCatchUpModel = State(
            initialValue: TodoCatchUpModel(
                todosModel: todosModel
            )
        )
        _globalSearchModel = State(
            initialValue:
                GitLabGlobalSearchModel(
                    accountID: accountID,
                    loader: providers.searchLoader
                )
        )
        _inboxModel = State(
            initialValue: GitLabInboxModel(
                loader: providers.inboxLoader
            )
        )
        _deepLinkResolutionModel = State(
            initialValue:
                GitLabDeepLinkResolutionModel(
                    accountID: accountID,
                    resolver:
                        GitLabDeepLinkRouteResolver(
                            projectLoader:
                                projectLoader,
                            pipelineLoader:
                                providers
                                .pipelineLoader
                        )
                )
        )
    }

    /// SPIKE: branches the composition root on the session's
    /// tolerant-decoded `providerID`. GitHub sessions run the
    /// read-only horizon (repo list, files, commits) with
    /// "unavailable" stubs everywhere else.
    static func makeProvider(
        session: GitLabStoredSession,
        appSession: AppSession,
        todoNotificationManager: GitLabTodoNotificationManager
    ) -> any GitProvider {
        if session.providerID == GitHubProvider.manifest.id {
            let gitHubSession = try! GitHubStoredSession.spikeInit(
                from: session
            )
            return GitHubProvider(
                session: gitHubSession,
                appSession: appSession
            )
        }

        if session.providerID == BitbucketProvider.manifest.id {
            return BitbucketProvider(
                session: try! BitbucketStoredSession(from: session)
            )
        }

        return GitLabProvider(
            session: session,
            appSession: appSession,
            todoNotificationManager:
                todoNotificationManager
        )
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(value: AppTab.home) {
                HomeView(
                    session: session,
                    accountID: accountID,
                    appSession: appSession,
                    model: homeDashboardModel,
                    todoCatchUpModel:
                        todoCatchUpModel,
                    providerManifest:
                        providerManifest,
                    assignedIssuesModel: assignedIssuesModel,
                    createdIssuesModel:
                        createdIssuesModel,
                    assignedMergeRequestsModel:
                        assignedMergeRequestsModel,
                    createdMergeRequestsModel:
                        createdMergeRequestsModel,
                    reviewRequestsModel:
                        reviewRequestsModel,
                    todosModel: todosModel,
                    projectsModel: projectsModel,
                    homePipelinesModel:
                        homePipelinesModel,
                    homeLayoutModel: homeLayoutModel,
                    issueLoader: issueLoader,
                    mergeRequestLoader: mergeRequestLoader,
                    mergeRequestApprovalService:
                        mergeRequestApprovalService,
                    mergeRequestMergeService:
                        mergeRequestMergeService,
                    pipelineLoader:
                        pipelineLoader,
                    discussionLoader: discussionLoader,
                    discussionMutator:
                        discussionMutator,
                    reactionService:
                        reactionService,
                    editService:
                        resourceEditService,
                    issueStatusService:
                        issueStatusService,
                    issueCreationService:
                        issueCreationService,
                    mergeRequestCreationService:
                        mergeRequestCreationService,
                    projectLoader: projectLoader,
                    projectStarringService:
                        projectStarringService,
                    userService: userService,
                    groupLoader: groupLoader,
                    commitLoader: commitLoader,
                    projectOverviewLoader:
                        projectOverviewLoader,
                    repositoryLoader:
                        repositoryLoader,
                    searchModel:
                        globalSearchModel,
                    inboxModel: inboxModel,
                    incomingRoute:
                        incomingRoute,
                    onResourceEdited:
                        reconcileEditedResource,
                    didOpenIncomingRoute: {
                        incomingRoute = nil
                        incomingLinkModel.clear()
                    },
                    onShowTodos: {
                        selectedTab = .inbox
                    },
                    onDashboardLoaded: publishSnapshot
                )
            } label: {
                Label(
                    AppTab.home.title,
                    systemImage:
                        AppTab.home.systemImage
                )
                .accessibilityIdentifier("tab.home")
            }

            Tab(value: AppTab.inbox) {
                if
                    providerManifest.supports(
                        .todos
                    )
                {
                    TodosView(
                    model: todosModel,
                    screenTitle: "Inbox",
                    usesInboxEmptyState: true,
                    issueLoader: issueLoader,
                    mergeRequestLoader:
                        mergeRequestLoader,
                    mergeRequestApprovalService:
                        mergeRequestApprovalService,
                    mergeRequestMergeService:
                        mergeRequestMergeService,
                    pipelineLoader:
                        pipelineLoader,
                    discussionLoader:
                        discussionLoader,
                    discussionMutator:
                        discussionMutator,
                    reactionService:
                        reactionService,
                    editService:
                        resourceEditService,
                    issueStatusService:
                        issueStatusService,
                    accountID: accountID,
                    appSession: appSession,
                    onResourceEdited:
                        reconcileEditedResource
                )
                } else {
                    FeatureInDevelopmentView(
                        featureTitle: "Inbox"
                    )
                }
            } label: {
                Label(
                    AppTab.inbox.title,
                    systemImage:
                        AppTab.inbox.systemImage
                )
                .accessibilityIdentifier("tab.inbox")
            }
            .badge(
                providerManifest.supports(.todos)
                    ? todosModel.pendingBadgeCount ?? 0
                    : 0
            )

            Tab(value: AppTab.search) {
                if
                    providerManifest.supports(
                        .search
                    )
                {
                    GitLabSearchTabView(
                    session: session,
                    accountID: accountID,
                    appSession: appSession,
                    searchModel: globalSearchModel,
                    searchLoader: searchLoader,
                    projectLoader: projectLoader,
                    projectStarringService:
                        projectStarringService,
                    userService: userService,
                    groupLoader: groupLoader,
                    issueLoader: issueLoader,
                    mergeRequestLoader:
                        mergeRequestLoader,
                    mergeRequestApprovalService:
                        mergeRequestApprovalService,
                    mergeRequestMergeService:
                        mergeRequestMergeService,
                    pipelineLoader:
                        pipelineLoader,
                    discussionLoader:
                        discussionLoader,
                    discussionMutator:
                        discussionMutator,
                    reactionService:
                        reactionService,
                    editService:
                        resourceEditService,
                    issueStatusService:
                        issueStatusService,
                    mergeRequestCreationService:
                        mergeRequestCreationService,
                    commitLoader: commitLoader,
                    repositoryLoader:
                        repositoryLoader,
                    overviewLoader:
                        projectOverviewLoader,
                    issueCreationService:
                        issueCreationService,
                    onResourceEdited:
                        reconcileEditedResource,
                    providerManifest: providerManifest
                )
                } else {
                    FeatureInDevelopmentView(
                        featureTitle: "Search"
                    )
                }
            } label: {
                Label(
                    AppTab.search.title,
                    systemImage:
                        AppTab.search.systemImage
                )
                .accessibilityIdentifier("tab.search")
            }
        }
        .environment(
            \.gitLabMarkdownRenderer,
            markdownRenderer
        )
        .environment(
            \.gitLabMarkdownImageLoader,
            markdownImageLoader
        )
        .environment(
            \.gitLabMarkdownMediaLoader,
            markdownMediaLoader
        )
        .environment(
            \.gitLabAvatarImageLoader,
            avatarImageLoader
        )
        .environment(
            \.gitLabMarkdownLinkHandler,
            GitLabMarkdownLinkHandler {
                url in
                guard
                    appSession.accounts
                        .contains(where: {
                            GitLabInAppLinkRouting
                                .shouldHandle(
                                    url,
                                    for: $0.host
                                )
                        })
                else {
                    return false
                }

                return incomingLinkModel
                    .receive(
                        url,
                        accounts:
                            appSession.accounts
                                .map(\.id),
                        activeAccountID:
                            appSession
                                .activeAccountID
                    )
            }
        )
        .environment(
            \.gitLabNativeNavigationAction,
            {
                route in
                selectedTab = .home
                incomingRoute = route
            }
        )
        .environment(
            \.gitLabDiffRenderer,
            diffRenderer
        )
        .environment(
            \.gitLabJobTraceLoader,
            jobTraceLoader
        )
        .environment(
            \.gitLabPipelineActionService,
            pipelineActionService
        )
        .environment(
            \.pipelineRelayDescriptors,
            sessionProviders.pipelineRelay
        )
        .environment(
            \.providerManifest,
            providerManifest
        )
        .environment(
            \.gitLabMentionService,
            mentionService
        )
        .accessibilityIdentifier("signedIn.tabView")
        .task(id: accountID) {
            await loadPendingTodoBadge()
        }
        .task(id: accountID) {
            let accountID = accountID
            let loader = sessionProviders.pipelineLoader
            let relayDescriptors = sessionProviders.pipelineRelay
            pipelineActivityTracker?.register(
                accountID: accountID,
                makeSource: { route in
                    PipelineDetailActivitySource(
                        accountID: accountID,
                        route: route,
                        loader: loader
                    )
                },
                makeRelayDescriptor: relayDescriptors.descriptor,
                finder: sessionProviders.projectOverviewLoader
                    as? any GitLabProjectPipelineFinding
            )
        }
        .onChange(
            of: appActionRouter.pending,
            initial: true
        ) { _, action in
            routeWidgetAction(action)
        }
        .onChange(of: todosModel.pendingBadgeCount) {
            publishSnapshot()
        }
        .task(
            id: incomingLinkModel.decision
        ) {
            await handleIncomingLink()
        }
        .task(
            id:
                todoNotificationRouteModel
                    .pendingAccountKey
        ) {
            await handleTodoNotificationRoute()
        }
        .alert(
            authenticationNoticeTitle,
            isPresented:
                authenticationNoticeIsPresented
        ) {
            Button("OK") {
                appSession
                    .dismissAuthenticationNotice()
            }
        } message: {
            Text(
                appSession.authenticationNotice?
                    .description
                    ?? ""
            )
        }
    }

    /// Inbox is a tab; the Home destinations (review queue, merge
    /// requests) are pushed by `HomeView`, which consumes the action.
    private func routeWidgetAction(
        _ action: SharedAppAction?
    ) {
        switch action {
        case .inbox:
            selectedTab = .inbox
            appActionRouter.consume()
        case .reviewQueue, .mergeRequests:
            selectedTab = .home
        case .paywall, nil:
            break
        }
    }

    /// Writes what the app has already loaded for extensions. A section
    /// that has not loaded keeps its previous snapshot content.
    private func publishSnapshot() {
        appSession.updateSnapshot(for: accountID) {
            snapshot in
            if reviewRequestsModel.hasLoaded {
                snapshot.counts.reviewRequests =
                    reviewRequestsModel.statCount
                snapshot.reviewRequests =
                    SharedSnapshot.mergeRequestRows(
                        reviewRequestsModel.items
                    )
            }
            if assignedMergeRequestsModel.hasLoaded {
                snapshot.counts.assignedMergeRequests =
                    assignedMergeRequestsModel.statCount
                snapshot.assignedMergeRequests =
                    SharedSnapshot.mergeRequestRows(
                        assignedMergeRequestsModel.items
                    )
            }
            if assignedIssuesModel.hasLoaded {
                snapshot.issues =
                    SharedSnapshot.issueRows(
                        assignedIssuesModel.items
                    )
            }
            if homePipelinesModel.status == .loaded {
                snapshot.counts.failedPipelines =
                    homePipelinesModel.failedPipelines
                    .count
                snapshot.pipelines =
                    SharedSnapshot.pipelineRows(
                        homePipelinesModel.pipelines
                    )
            }
            if let todoCount =
                todosModel.pendingBadgeCount
            {
                snapshot.counts.todos = todoCount
                snapshot.todos = SharedSnapshot.todoRows(
                    todosModel.pendingTodos
                )
            }
        }
    }

    private func loadPendingTodoBadge() async {
        await todosModel.loadIfNeeded()
        guard
            !Task.isCancelled,
            let error = todosModel.authenticationFailure
        else {
            return
        }
        await appSession.handleAuthenticationFailure(
            error,
            for: accountID
        )
    }

    private func handleTodoNotificationRoute()
        async
    {
        guard
            todoNotificationRouteModel
                .pendingAccountKey
                == GitLabTodoNotificationManager
                    .accountKey(for: accountID)
        else {
            return
        }

        selectedTab = .inbox
        await todosModel.refresh()
        guard !Task.isCancelled else {
            return
        }
        todoNotificationRouteModel.clear()
    }

    private func handleIncomingLink() async {
        guard
            case let .open(
                expectedAccountID,
                target,
                sourceURL
            ) = incomingLinkModel.decision,
            expectedAccountID == accountID
        else {
            deepLinkResolutionModel.cancel()
            return
        }

        await deepLinkResolutionModel.resolve(
            target,
            for: expectedAccountID,
            sourceURL: sourceURL
        )
        guard !Task.isCancelled else {
            return
        }

        switch deepLinkResolutionModel.state {
        case let .resolved(
            route,
            resolvedSourceURL
        ):
            guard
                incomingLinkModel.pendingURL
                    == resolvedSourceURL,
                case let .open(
                    currentAccountID,
                    _,
                    currentSourceURL
                ) = incomingLinkModel
                    .decision,
                currentAccountID == accountID,
                currentSourceURL
                    == resolvedSourceURL
            else {
                return
            }

            selectedTab = .home
            await Task.yield()
            incomingRoute = route
        case let .failed(
            failedSourceURL,
            error
        ):
            if error.requiresReauthentication {
                incomingLinkModel
                    .preserveForAccountTransition()
                await appSession
                    .handleAuthenticationFailure(
                        error,
                        for: accountID
                    )
            } else {
                incomingLinkModel
                    .offerBrowserFallback(
                        for: failedSourceURL
                    )
            }
        case .idle, .resolving:
            break
        }
    }

    private func reconcileEditedResource(
        _ result: GitLabResourceEditResult
    ) {
        let removedHomePreview =
            homeDashboardModel
                .reconcileEditedResource(
                    result,
                    currentUserID:
                        accountID.userID
                )
        todosModel
            .reconcileEditedResource(result)
        globalSearchModel
            .reconcileEditedResource(
                result,
                for: accountID
            )

        if case let .issue(issue) = result {
            let remainsAssigned =
                issue.isAssignedOpenWork(
                    for: accountID.userID
                )
            let wasPresent =
                assignedIssuesModel
                .reconcileAssignedIssue(
                    issue,
                    currentUserID:
                        accountID.userID
                )
            let removed =
                !remainsAssigned
                && wasPresent
            if removed {
                Task {
                    await assignedIssuesModel
                        .refresh()
                }
            }

            let remainsCreated =
                issue.isOpenWork(
                    for: .created,
                    userID:
                        accountID.userID
                )
            let wasInCreated =
                createdIssuesModel
                    .reconcileIssue(
                        issue,
                        mode: .created,
                        currentUserID:
                            accountID.userID
                    )
            if !remainsCreated && wasInCreated {
                Task {
                    await createdIssuesModel
                        .refresh()
                }
            }
        }

        if
            case let .mergeRequest(
                mergeRequest
            ) = result
        {
            let remainsAssigned =
                mergeRequest.isOpenWork(
                    for: .assigned,
                    userID: accountID.userID
                )
            let wasInAssigned =
                assignedMergeRequestsModel
                    .reconcileMergeRequest(
                        mergeRequest,
                        mode: .assigned,
                        currentUserID:
                            accountID.userID
                    )
            let removedAssigned =
                !remainsAssigned
                && wasInAssigned

            let remainsCreated =
                mergeRequest.isOpenWork(
                    for: .created,
                    userID: accountID.userID
                )
            let wasInCreated =
                createdMergeRequestsModel
                    .reconcileMergeRequest(
                        mergeRequest,
                        mode: .created,
                        currentUserID:
                            accountID.userID
                    )
            let removedCreated =
                !remainsCreated
                && wasInCreated

            let remainsReviewRequested =
                mergeRequest.isOpenWork(
                    for: .reviewRequested,
                    userID: accountID.userID
                )
            let wasInReviewRequests =
                reviewRequestsModel
                    .reconcileMergeRequest(
                        mergeRequest,
                        mode: .reviewRequested,
                        currentUserID:
                            accountID.userID
                    )
            let removedReviewRequested =
                !remainsReviewRequested
                && wasInReviewRequests

            if
                removedAssigned
                    || removedCreated
                    || removedReviewRequested
            {
                Task {
                    if removedAssigned {
                        await assignedMergeRequestsModel
                            .refresh()
                    }
                    if removedCreated {
                        await createdMergeRequestsModel
                            .refresh()
                    }
                    if removedReviewRequested {
                        await reviewRequestsModel
                            .refresh()
                    }
                }
            }
        }

        if removedHomePreview {
            Task {
                await homeDashboardModel
                    .refresh()
            }
        }
    }

    /// GitHub sessions live alongside GitLab ones, so the notice
    /// names the active provider instead of hardcoding "GitLab".
    private var authenticationNoticeTitle: String {
        "\(providerManifest.displayName) Session Ended"
    }

    private var authenticationNoticeIsPresented:
        Binding<Bool>
    {
        Binding {
            appSession.authenticationNotice != nil
        } set: { isPresented in
            if !isPresented {
                appSession
                    .dismissAuthenticationNotice()
            }
        }
    }
}

