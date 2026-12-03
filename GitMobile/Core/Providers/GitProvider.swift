import Foundation

/// A feature horizon (bugs, MRs, pipelines, …) a provider can serve.
/// Entries a manifest omits are hidden from the UI and their entry
/// points render the in-development placeholder, instead of leading
/// users into provider stub errors.
nonisolated enum ProviderHorizon: String, Sendable, CaseIterable {
    case repository
    case commits
    case issues
    /// Writing to issues: creation, edits, state/status changes,
    /// comments and reactions. Read-only issue providers omit it.
    case issueWrite
    /// Cross-project "My issues" feeds on the Home dashboard.
    case homeIssues
    case mergeRequests
    /// Writing to merge requests: creation, edits, close/reopen, merge,
    /// approvals, comments, reactions, thread resolution and the diff
    /// review bar. Read-only merge request providers omit it.
    case mergeRequestWrite
    /// GitLab-style approval rules and the merge-readiness card on the
    /// merge request detail. Providers without it show their own
    /// status card (GitHub: checks and reviews).
    case mergeRequestApprovals
    /// Cross-project "Assigned merge requests" feeds on the Home
    /// dashboard.
    case homeMergeRequests
    case pipelines
    /// Retry/cancel/play on pipelines and jobs.
    case pipelineActions
    /// Live Activity tracking and following of pipelines.
    case pipelineTracking
    /// Cross-project pipeline modules on the Home dashboard.
    case homePipelines
    case todos
    case search
    /// File blame. Providers without a blame API omit it, which hides
    /// the Blame action on the file screen.
    case blame
    /// Starring projects. Providers without stars omit it, which hides
    /// the Star action on the project card.
    case starring
    /// The project card's tools grid (boards, milestones, wiki, …).
    case projectTools
}

/// Identity of a git hosting provider the app can sign into.
nonisolated struct ProviderManifest: Sendable, Equatable {
    let id: String
    let displayName: String

    /// The company whose service this provider connects to, for use
    /// in user-visible trademark notices ("…not affiliated with
    /// \(trademarkHolder)…").
    let trademarkHolder: String

    /// Horizons this provider currently serves end-to-end.
    let horizons: Set<ProviderHorizon>

    init(
        id: String,
        displayName: String,
        trademarkHolder: String,
        horizons: Set<ProviderHorizon> = Set(ProviderHorizon.allCases)
    ) {
        self.id = id
        self.displayName = displayName
        self.trademarkHolder = trademarkHolder
        self.horizons = horizons
    }

    func supports(_ horizon: ProviderHorizon) -> Bool {
        horizons.contains(horizon)
    }
}

extension ProviderManifest {
    /// The API access issue screens may act with: the account's own
    /// access, narrowed to read-only when the provider does not serve
    /// issue writes (so create/edit/comment/react controls stay hidden).
    func issueAPIAccess(
        _ accountAccess: APIAccess
    ) -> APIAccess {
        supports(.issueWrite) ? accountAccess : .readOnly
    }
}

extension ProviderManifest {
    /// Screen titles for what the provider calls merge requests. The
    /// merge request UI is shared, so only titles and tile labels use
    /// these; running copy keeps GitLab's wording.
    var mergeRequestTitle: String {
        id == GitHubProvider.manifest.id
            ? "Pull Request" : "Merge Request"
    }

    var mergeRequestsTitle: String {
        mergeRequestTitle + "s"
    }

    /// Sentence-case label of the project "Work" row.
    var mergeRequestsRowTitle: String {
        id == GitHubProvider.manifest.id
            ? "Pull requests" : "Merge requests"
    }

    var mergeRequestsShortTitle: String {
        id == GitHubProvider.manifest.id ? "PRs" : "MRs"
    }

    /// The API access merge request screens may act with: the
    /// account's own access, narrowed to read-only when the provider
    /// does not serve merge request writes (so create/edit/comment/
    /// approve/merge controls stay hidden).
    func mergeRequestAPIAccess(
        _ accountAccess: APIAccess
    ) -> APIAccess {
        supports(.mergeRequestWrite) ? accountAccess : .readOnly
    }
}

extension AppSession {
    /// Merge-request-screen API access of `accountID`, narrowed by
    /// the signed-in provider's manifest.
    func mergeRequestAPIAccess(
        for accountID: AccountID
    ) -> APIAccess {
        let accountAccess =
            accounts.first { $0.id == accountID }?
            .apiAccess ?? .readOnly
        let manifest =
            storedSession.flatMap {
                KnownProviders.manifest(forID: $0.providerID)
            } ?? GitLabProvider.manifest
        return manifest.mergeRequestAPIAccess(accountAccess)
    }

    /// Issue-screen API access of `accountID`, narrowed by the
    /// signed-in provider's manifest.
    func issueAPIAccess(
        for accountID: AccountID
    ) -> APIAccess {
        let accountAccess =
            accounts.first { $0.id == accountID }?
            .apiAccess ?? .readOnly
        let manifest =
            storedSession.flatMap {
                KnownProviders.manifest(forID: $0.providerID)
            } ?? GitLabProvider.manifest
        return manifest.issueAPIAccess(accountAccess)
    }
}

/// Every manifest the app knows how to sign into, whether or not the
/// signed-in horizon is complete yet — the disclaimer on shared
/// surfaces (footers, sign-in landing) covers them all so text does
/// not change as providers ship.
nonisolated enum KnownProviders {
    static let all: [ProviderManifest] = [
        GitLabProvider.manifest,
        GitHubProvider.manifest,
        BitbucketProvider.manifest,
    ]

    static func manifest(forID id: String) -> ProviderManifest? {
        all.first { $0.id == id }
    }
}

extension HomeModule {
    /// The horizon this dashboard module is built on. `nil` modules
    /// (recent projects) come from the repository horizon every
    /// provider supports, so they are always shown.
    var horizon: ProviderHorizon? {
        switch self {
        case .activePipelines, .failedPipelines, .recentPipelines:
            .homePipelines
        case .assignedMergeRequests:
            .homeMergeRequests
        case .myIssues:
            .homeIssues
        case .todos:
            .todos
        case .starredProjects:
            nil
        case .recentProjects:
            nil
        }
    }

    /// Modules a manifest's horizons can serve. Starring rides on a
    /// write capability the spike providers do not have, so modules
    /// without a horizon need an explicit reason to hide.
    func isSupported(
        by manifest: ProviderManifest
    ) -> Bool {
        guard let horizon else {
            return self != .starredProjects
                || manifest.id == GitLabProvider.manifest.id
        }
        return manifest.supports(horizon)
    }
}

/// Builds the unified unofficial-client trademark notice from the
/// manifests it must cover, so adding a provider extends the notice
/// without new copy.
nonisolated enum ProviderDisclaimer {
    static func notice(
        for manifests: [ProviderManifest]
    ) -> String {
        let holders = manifests.map(\.trademarkHolder)

        let holderList: String
        switch holders.count {
        case 0:
            holderList = "their respective owners"
        case 1:
            holderList = holders[0]
        case 2:
            holderList = "\(holders[0]) or \(holders[1])"
        default:
            holderList = holders
                .dropLast()
                .joined(separator: ", ")
                + ", or \(holders.last ?? "")"
        }

        let trimmedHolderList =
            holderList.hasSuffix(".")
            ? String(holderList.dropLast())
            : holderList

        return "Unofficial client. "
            + "\(AppBranding.appName) is not affiliated with, "
            + "endorsed by, sponsored by, or approved by "
            + trimmedHolderList
            + ". Their names and logos are trademarks of their "
            + "respective owners."
    }

    /// Notice covering every known provider — the landing and footer
    /// surfaces.
    static func globalNotice() -> String {
        notice(for: KnownProviders.all)
    }

    /// Notice scoped to the provider of a signed-in session.
    static func notice(
        forProviderID providerID: String
    ) -> String {
        notice(
            for: KnownProviders
                .manifest(forID: providerID)
                .map { [$0] }
                ?? []
        )
    }
}

/// Session-scoped capabilities a signed-in git provider serves.
/// Each property is an existing feature loading/serving or rendering
/// protocol, so models keep depending on capabilities instead of
/// concrete Live types.
nonisolated struct SessionProviders: Sendable {
    let issueLoader: any IssueLoading
    let mergeRequestLoader:
        any MergeRequestLoading
            & MergeRequestApprovalLoading
            & MergeRequestDiffLoading
            & MergeRequestDiffSummaryLoading
    let mergeRequestApprovalService:
        any MergeRequestApprovalServing
    let mergeRequestMergeService:
        any MergeRequestMergeServing
    let mergeRequestCreationService:
        any MergeRequestCreationServing
    let pipelineLoader: any PipelineLoading
    let pipelineActionService: any PipelineActionServing
    let jobTraceLoader: any JobTraceLoading
    let discussionLoader: any DiscussionLoading
    let discussionMutator: any DiscussionMutating
    let reactionService:
        any EmojiReactionLoading
            & EmojiReactionMutating
    let resourceEditService: any ResourceEditing
    let issueStatusService: any IssueStatusServing
    let issueCreationService: any IssueCreationServing
    let mentionService: any MentionSearching
    let searchLoader: any SearchLoading
    let projectLoader: any ProjectLoading & ProjectResolving
    let projectStarringService: any ProjectStarringServing
    let userService: any UserServing
    let groupLoader: any GroupLoading
    let commitLoader: any CommitLoading
    let projectOverviewLoader: any ProjectOverviewLoading
    let repositoryLoader: any RepositoryLoading
    let todoLoader: any TodoLoading & TodoMutating
    let inboxLoader: any InboxLoading
    let homeDashboardLoader: any HomeDashboardLoading
    let homePipelinesLoader: any HomePipelinesLoading
    let markdownRenderer: any MarkdownRendering
    let markdownImageLoader: any MarkdownImageLoading
    let markdownMediaLoader: any MarkdownMediaLoading
    let avatarImageLoader: any AvatarImageLoading
    let diffRenderer: any DiffRendering
    /// Hands tracked pipelines to the update relay; `.none` for
    /// providers the relay has no webhook for.
    let pipelineRelay: PipelineRelayDescriptorFactory

    init(
        issueLoader: any IssueLoading,
        mergeRequestLoader: any
            MergeRequestLoading
            & MergeRequestApprovalLoading
            & MergeRequestDiffLoading
            & MergeRequestDiffSummaryLoading,
        mergeRequestApprovalService: any
            MergeRequestApprovalServing,
        mergeRequestMergeService: any
            MergeRequestMergeServing,
        mergeRequestCreationService: any
            MergeRequestCreationServing,
        pipelineLoader: any PipelineLoading,
        pipelineActionService: any
            PipelineActionServing,
        jobTraceLoader: any JobTraceLoading,
        discussionLoader: any DiscussionLoading,
        discussionMutator: any DiscussionMutating,
        reactionService: any
            EmojiReactionLoading
            & EmojiReactionMutating,
        resourceEditService: any ResourceEditing,
        issueStatusService: any IssueStatusServing,
        issueCreationService: any IssueCreationServing,
        mentionService: any MentionSearching,
        searchLoader: any SearchLoading,
        projectLoader: any ProjectLoading
            & ProjectResolving,
        projectStarringService: any
            ProjectStarringServing,
        userService: any UserServing,
        groupLoader: any GroupLoading,
        commitLoader: any CommitLoading,
        projectOverviewLoader: any
            ProjectOverviewLoading,
        repositoryLoader: any RepositoryLoading,
        todoLoader: any TodoLoading
            & TodoMutating,
        inboxLoader: any InboxLoading,
        homeDashboardLoader: any
            HomeDashboardLoading,
        homePipelinesLoader: any
            HomePipelinesLoading,
        markdownRenderer: any MarkdownRendering,
        markdownImageLoader: any
            MarkdownImageLoading,
        markdownMediaLoader: any
            MarkdownMediaLoading,
        avatarImageLoader: any AvatarImageLoading,
        diffRenderer: any DiffRendering,
        pipelineRelay: PipelineRelayDescriptorFactory = .none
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
        self.groupLoader = groupLoader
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
        self.pipelineRelay = pipelineRelay
    }
}

/// A git hosting provider: builds the session-scoped capabilities
/// for a signed-in session. A future provider (e.g. GitHub)
/// implements this protocol and is wired in at the composition root.
nonisolated protocol GitProvider: Sendable {
    var manifest: ProviderManifest { get }
    var providers: SessionProviders { get }
}
