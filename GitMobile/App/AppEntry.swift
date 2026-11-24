import Foundation
import SwiftUI
import UserNotifications

@main
struct GitMobileApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var appSession = AppSession(
        credentialStore: KeychainGitLabCredentialStore(),
        accountIndexStore:
            UserDefaultsGitLabAccountIndexStore(),
        responseCache: FileGitLabResponseCache(),
        avatarResponseCache:
            FileGitLabResponseCache(
                rootDirectory:
                    URL.cachesDirectory
                    .appending(
                        path:
                            "GitMobileGitLabAvatarCache",
                        directoryHint:
                            .isDirectory
                    )
            ),
        jobTraceStore:
            FileGitLabJobTraceStore(),
        discussionDraftStore:
            FileGitLabDiscussionDraftStore(),
        resourceEditDraftStore:
            FileGitLabResourceEditDraftStore(),
        issueCreationDraftStore:
            FileGitLabIssueCreationDraftStore(),
        snapshotWriter: SharedSnapshotWriter(
            store: SnapshotStore.appGroup()
        )
    )
    @State private var incomingLinkModel =
        GitLabIncomingLinkModel()
    @State private var todoNotificationManager =
        GitLabTodoNotificationManager()
    @State private var todoNotificationRouteModel:
        GitLabTodoNotificationRouteModel
    @State private var appearanceStore = AppAppearanceStore()
    @State private var accountAccentStore = AccountAccentThemeStore()
    @State private var entitlementProvider = LocalEntitlementProvider(
        productID: LocalEntitlementProvider.configuredProductID()
    )
    @State private var proStore = ProEntitlementStore(
        sink: AppGroupProEntitlementStore.appGroup().map(
            WidgetReloadingProSink.init
        )
    )
    @State private var appActionRouter = AppActionRouter()
    @State private var pipelineActivityTracker =
        PipelineActivityTracker()
    private let todoNotificationDelegate:
        GitLabTodoNotificationDelegate

    init() {
        Theme.configureUIKitAppearance()

        let routeModel =
            GitLabTodoNotificationRouteModel()
        _todoNotificationRouteModel = State(
            initialValue: routeModel
        )
        let delegate =
            GitLabTodoNotificationDelegate(
                routeModel: routeModel
            )
        todoNotificationDelegate = delegate
        UNUserNotificationCenter.current()
            .delegate = delegate
    }

    var body: some Scene {
        WindowGroup {
            rootContent
                .appTheme()
                .environment(appearanceStore)
                .environment(accountAccentStore)
                .environment(
                    \.entitlementProvider,
                    entitlementProvider
                )
                .tint(accountAccentStore.theme.accentColor)
                .preferredColorScheme(
                    appearanceStore.appearance.colorScheme
                )
                .environment(appSession)
                .environment(proStore)
                .environment(appActionRouter)
                .environment(pipelineActivityTracker)
                .environment(
                    todoNotificationManager
                )
                .environment(
                    todoNotificationRouteModel
                )
                .task {
                    await proStore.run()
                }
                .task {
                    pipelineActivityTracker.isProActive = {
                        [proStore] in proStore.isProActive
                    }
                    await pipelineActivityTracker
                        .endLeftoverActivities()
                }
                .task {
                    await appSession.restore()
                    if let accountID = appSession.activeAccountID {
                        accountAccentStore.load(for: accountID)
                    }
                    appSession.snapshotWriter.removeAll(
                        keeping: Set(
                            appSession.committedAccountIDs
                                .map(\.snapshotKey)
                        )
                    )
                    await todoNotificationManager
                        .refreshAuthorization()
                    await todoNotificationManager
                        .reconcileAccounts(
                            appSession
                                .committedAccountIDs
                        )
                    if prunesPipelineSubscriptions {
                        await pipelineActivityTracker
                            .removeSubscriptions(
                                keepingAccounts: Set(
                                    appSession.committedAccountIDs
                                )
                            )
                    }
                }
                .onChange(of: scenePhase) {
                    _, phase in
                    guard phase == .background else {
                        return
                    }
                    todoNotificationManager
                        .scheduleRefresh()
                }
                .onChange(of: scenePhase) {
                    _, phase in
                    guard phase == .active else {
                        return
                    }
                    pipelineActivityTracker.refreshAll()
                    Task {
                        await entitlementProvider.refresh()
                    }
                }
                .onChange(
                    of:
                        appSession
                            .activeAccountID
                ) { _, accountID in
                    if let accountID {
                        accountAccentStore.load(
                            for: accountID
                        )
                    }
                }
                .onChange(
                    of:
                        appSession
                            .committedAccountIDs
                ) { _, accountIDs in
                    Task {
                        await todoNotificationManager
                            .reconcileAccounts(
                                accountIDs
                            )
                    }
                }
                .onOpenURL { url in
                    if let action = SharedAppAction(url: url) {
                        Task {
                            await receive(action)
                        }
                        return
                    }
                    incomingLinkModel.receive(
                        url,
                        accounts:
                            appSession.accounts
                                .map(\.id),
                        activeAccountID:
                            appSession.activeAccountID
                    )
                }
        }
        .backgroundTask(
            .appRefresh(
                GitLabTodoNotificationManager
                    .backgroundTaskIdentifier
            )
        ) {
            await todoNotificationManager
                .performBackgroundRefresh(
                    appSession: appSession
                )
        }
    }

    /// The activity fixture has no signed-in account, so pruning
    /// subscriptions of removed accounts would wipe its own.
    private var prunesPipelineSubscriptions: Bool {
        #if DEBUG
            return !usesPipelineActivityFixture
                && !ProcessInfo.processInfo.arguments.contains(
                    "branch_follow_preset"
                )
        #else
            return true
        #endif
    }

    /// Widget and control links: gate on Pro once the first entitlement
    /// check is in, so a subscriber opening the app cold is not sent to
    /// the paywall.
    private func receive(_ action: SharedAppAction) async {
        if !proStore.hasLoadedEntitlements {
            await proStore.refreshEntitlements()
        }
        appActionRouter.receive(
            action,
            isProActive: proStore.isProActive
        )
    }

    @ViewBuilder
    private var rootContent: some View {
        #if DEBUG
            if
                usesTodoCatchUpFixture
            {
                TodoCatchUpFixtureView()
            } else if
                usesGroupFixture
            {
                GitLabGroupFixtureView()
            } else if
                usesRepositoryFixture
            {
                GitLabRepositoryFixtureView()
            } else if
                usesTodoNotificationFixture
            {
                GitLabTodoNotificationFixtureView()
            } else if
                usesP308ApprovalFixture
            {
                GitLabMergeRequestApprovalFixtureView()
            } else if
                usesP309PipelineFixture
            {
                GitLabPipelineFixtureView()
            } else if
                usesPipelineActivityFixture
            {
                GitLabPipelineActivityFixtureView()
            } else if
                usesGitHubActionsFixture
            {
                GitHubActionsFixtureView()
            } else if
                usesGitHubIssuesFixture
            {
                GitHubIssuesFixtureView()
            } else if
                usesGitHubPullRequestsFixture
            {
                GitHubPullRequestsFixtureView()
            } else if
                usesGitHubInboxHomeSearchFixture
            {
                GitHubInboxHomeSearchFixtureView()
            } else if
                usesP312MergeFixture
            {
                GitLabMergeRequestMergeFixtureView()
            } else if
                usesProPaywallFixture
            {
                NavigationStack {
                    ProPaywallView()
                }
            } else {
                AppRootView(
                    incomingLinkModel:
                        incomingLinkModel
                )
            }
        #else
            AppRootView(
                incomingLinkModel:
                    incomingLinkModel
            )
        #endif
    }

    #if DEBUG
        private var usesGitHubActionsFixture: Bool {
            ProcessInfo.processInfo.arguments.contains(
                "g1_github_actions_fixture"
            )
        }

        private var usesGitHubIssuesFixture: Bool {
            ProcessInfo.processInfo.arguments.contains(
                "g3_github_issues_fixture"
            )
        }

        private var usesGitHubPullRequestsFixture: Bool {
            ProcessInfo.processInfo.arguments.contains(
                "g4_github_pulls_fixture"
            )
        }

        private var usesGitHubInboxHomeSearchFixture: Bool {
            ProcessInfo.processInfo.arguments.contains(
                "g5_github_inbox_fixture"
            )
                || ProcessInfo.processInfo.arguments.contains(
                    "g5_github_home_fixture"
                )
                || ProcessInfo.processInfo.arguments.contains(
                    "g5_github_search_fixture"
                )
        }

        private var usesPipelineActivityFixture: Bool {
            ProcessInfo.processInfo.arguments.contains(
                "e7_pipeline_activity_fixture"
            )
        }

        private var usesTodoCatchUpFixture: Bool {
            let arguments =
                ProcessInfo.processInfo.arguments
            return arguments.contains(
                "todo_catch_up_fixture"
            )
                || arguments.contains(
                    "-todo_catch_up_fixture"
                )
        }

        private var usesGroupFixture: Bool {
            let arguments =
                ProcessInfo.processInfo.arguments
            return arguments.contains("group_fixture")
                || arguments.contains("breadcrumb_fixture")
                || arguments.contains("breadcrumb_user_fixture")
        }

        private var usesProPaywallFixture: Bool {
            let arguments =
                ProcessInfo.processInfo.arguments
            return arguments.contains(
                "pro_paywall_fixture"
            )
                || arguments.contains(
                    "-pro_paywall_fixture"
                )
        }

        private var usesRepositoryFixture: Bool {
            let arguments =
                ProcessInfo.processInfo.arguments
            return arguments.contains(
                "repository_fixture"
            )
                || arguments.contains(
                    "-repository_fixture"
                )
        }

        private var
            usesTodoNotificationFixture:
            Bool
        {
            let arguments =
                ProcessInfo.processInfo
                    .arguments
            return arguments.contains(
                "todo_notification_fixture"
            )
                || arguments.contains(
                    "-todo_notification_fixture"
                )
        }

        private var
            usesP308ApprovalFixture:
            Bool
        {
            let arguments =
                ProcessInfo.processInfo
                    .arguments
            return arguments.contains(
                "p3_08_approval_fixture"
            )
                || arguments.contains(
                    "-p3_08_approval_fixture"
                )
        }

        private var
            usesP309PipelineFixture:
            Bool
        {
            let arguments =
                ProcessInfo.processInfo
                    .arguments
            return arguments.contains(
                "p3_09_pipeline_fixture"
            )
                || arguments.contains(
                    "-p3_09_pipeline_fixture"
                )
        }

        private var
            usesP312MergeFixture:
            Bool
        {
            let arguments =
                ProcessInfo.processInfo
                    .arguments
            return arguments.contains(
                "p3_12_merge_fixture"
            )
                || arguments.contains(
                    "-p3_12_merge_fixture"
                )
        }
    #endif
}
