import SwiftUI

// MARK: - Work section

struct GitLabProjectWorkSection: View {
    let project: Project
    let overviewModel: GitLabProjectOverviewModel?
    let repositoryLoader: any RepositoryBrowsing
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
    let pipelineLoader: any GitLabPipelineLoading
    let discussionLoader: any GitLabDiscussionLoading
    let discussionMutator: any
        GitLabDiscussionMutating
    let reactionService:
        any GitLabEmojiReactionLoading
            & GitLabEmojiReactionMutating
    let editService: any GitLabResourceEditing
    let issueStatusService: any
        GitLabIssueStatusServing
    let issueCreationService: any
        GitLabIssueCreationServing
    let mergeRequestCreationService:
        any GitLabMergeRequestCreationServing
    let overviewLoader: any
        GitLabProjectOverviewLoading
    let apiAccess: GitLabAPIAccess
    let accountID: GitLabAccountID
    let appSession: AppSession
    let onResourceEdited:
        (GitLabResourceEditResult) -> Void
    let isAccountCurrent:
        @MainActor () -> Bool
    let providerManifest: ProviderManifest

    var body: some View {
        DetailSection(title: "Work") {
            VStack(spacing: 2) {
                if
                    providerManifest.supports(
                        .mergeRequests
                    )
                {
                    if
                        project
                            .mergeRequestsAccessLevel?
                            .isDisabled == true
                    {
                        GitLabProjectWorkRow(
                            title: providerManifest.mergeRequestsRowTitle,
                            systemImage:
                                "arrow.triangle.pull",
                            tint: .pink,
                            value: "Off"
                        )
                        .opacity(0.6)
                    } else {
                    NavigationLink {
                        GitLabProjectMergeRequestsView(
                            project: project,
                            loader: mergeRequestLoader,
                            approvalService:
                                mergeRequestApprovalService,
                            mergeService:
                                mergeRequestMergeService,
                            pipelineLoader:
                                pipelineLoader,
                            discussionLoader:
                                discussionLoader,
                            discussionMutator:
                                discussionMutator,
                            reactionService:
                                reactionService,
                            editService: editService,
                            apiAccess:
                                providerManifest
                                .mergeRequestAPIAccess(
                                    apiAccess
                                ),
                            branchLoader:
                                repositoryLoader,
                            creationService:
                                mergeRequestCreationService,
                            accountID: accountID,
                            appSession: appSession,
                            onResourceEdited:
                                onResourceEdited
                        )
                    } label: {
                        GitLabProjectWorkRow(
                            title: providerManifest.mergeRequestsRowTitle,
                            systemImage:
                                "arrow.triangle.pull",
                            tint: .pink,
                            value:
                                openMergeRequestText
                        )
                    }
                    .accessibilityIdentifier(
                        "project.work.mergeRequests"
                    )
                }
            }

            if providerManifest.supports(.issues) {
                if
                    project.issuesAccessLevel?
                    .isDisabled == true
                {
                    GitLabProjectWorkRow(
                        title: "Issues",
                        systemImage: "sphere",
                        tint: .accentColor,
                        value: "Off"
                    )
                    .opacity(0.6)
                } else {
                    NavigationLink {
                        GitLabProjectIssuesView(
                            project: project,
                            apiAccess:
                                providerManifest
                                .issueAPIAccess(
                                    apiAccess
                                ),
                            loader: issueLoader,
                            discussionLoader:
                                discussionLoader,
                            discussionMutator:
                                discussionMutator,
                            reactionService:
                                reactionService,
                            editService: editService,
                            issueStatusService:
                                issueStatusService,
                            issueCreationService:
                                issueCreationService,
                            accountID: accountID,
                            appSession: appSession,
                            onResourceEdited:
                                onResourceEdited
                        )
                    } label: {
                        GitLabProjectWorkRow(
                            title: "Issues",
                            systemImage: "sphere",
                            tint: .accentColor,
                            value: openIssuesText
                        )
                    }
                    .accessibilityIdentifier(
                        "project.work.issues"
                    )
                }
            }

            if
                providerManifest.supports(
                    .pipelines
                )
            {
                NavigationLink {
                    GitLabProjectPipelinesView(
                        project: project,
                        overviewLoader: overviewLoader,
                        pipelineLoader: pipelineLoader,
                        accountID: accountID,
                        appSession: appSession,
                        apiAccess: apiAccess,
                        isAccountCurrent:
                            isAccountCurrent
                    )
                } label: {
                    GitLabProjectWorkRow(
                        title: "Pipelines",
                        systemImage: "dial.medium",
                        tint: .orange,
                        value: latestPipelineStatus
                    )
                }
                .accessibilityIdentifier(
                    "project.work.pipelines"
                )
            }

                NavigationLink {
                    GitLabProjectBranchListView(
                        project: project,
                        loader: repositoryLoader,
                        accountID: accountID,
                        appSession: appSession,
                        canFollowPipelines:
                            providerManifest.supports(
                                .pipelines
                            )
                            && providerManifest.supports(
                                .pipelineTracking
                            )
                    )
                } label: {
                    GitLabProjectWorkRow(
                        title: "Branches",
                        systemImage:
                            "arrow.triangle.branch",
                        tint: .teal,
                        value: branchText
                    )
                }
                .accessibilityIdentifier(
                    "project.work.branches"
                )

                NavigationLink {
                    GitLabProjectTagsView(
                        project: project,
                        loader: repositoryLoader,
                        accountID: accountID,
                        appSession: appSession
                    )
                } label: {
                    GitLabProjectWorkRow(
                        title: "Tags",
                        systemImage: "ticket",
                        tint: .pink,
                        value: tagText
                    )
                }
                .accessibilityIdentifier(
                    "project.work.tags"
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var openMergeRequestText: String {
        if
            case let .loaded(count) =
                overviewModel?
                .openMergeRequestCount,
            let count
        {
            return count.formatted()
        }
        return "–"
    }

    private var openIssuesText: String {
        if
            case let .loaded(count) =
                overviewModel?.openIssueCount,
            let count
        {
            return count.formatted()
        }
        return project.openIssuesCount
            .map { $0.formatted() } ?? "–"
    }

    private var latestPipelineStatus: String {
        if
            case let .loaded(pipeline) =
                overviewModel?.latestPipeline,
            let pipeline
        {
            return pipeline.status.title
        }
        return "–"
    }

    private var branchText: String {
        if
            case let .loaded(count) =
                overviewModel?.branchCount,
            let count
        {
            return count.formatted()
        }
        return "–"
    }

    private var tagText: String {
        if
            case let .loaded(count) =
                overviewModel?.tagCount,
            let count
        {
            return count.formatted()
        }
        return "–"
    }
}

// MARK: - Work row

struct GitLabProjectWorkRow: View {
    let title: String
    let systemImage: String
    let tint: Color
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.appSubheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(tint, in: .rect(cornerRadius: 8))
                .accessibilityHidden(true)

            Text(title)
                .font(.appSubheadline)
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            Text(value)
                .font(.appSubheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Image(systemName: "chevron.right")
                .font(.appCaption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Tools grid

private struct GitLabProjectTool: Identifiable {
    let title: String
    let systemImage: String
    let tint: Color
    let id: String
    /// Horizon solving the tool, or `nil` when it works for
    /// every provider. Tools without a served horizon do not
    /// appear in the grid.
    let horizon: ProviderHorizon?

    /// The tools each covered tool really serves. `nil` means the
    /// tool works for every provider.
    static let all: [GitLabProjectTool] = [
        .init(
            title: "Boards",
            systemImage: "rectangle.split.3x1",
            tint: .purple,
            id: "boards",
            horizon: nil
        ),
        .init(
            title: "Labels",
            systemImage: "tag.circle.fill",
            tint: .indigo,
            id: "labels",
            horizon: .issues
        ),
        .init(
            title: "Milestones",
            systemImage: "flag.fill",
            tint: .indigo,
            id: "milestones",
            horizon: nil
        ),
        .init(
            title: "Wiki",
            systemImage: "book.fill",
            tint: .blue,
            id: "wiki",
            horizon: nil
        ),
        .init(
            title: "Activity",
            systemImage: "bolt.fill",
            tint: .blue,
            id: "activity",
            horizon: nil
        ),
        .init(
            title: "Members",
            systemImage: "person.2.fill",
            tint: .gray,
            id: "members",
            horizon: nil
        ),
        .init(
            title: "Registry",
            systemImage: "shippingbox.fill",
            tint: .orange,
            id: "registry",
            horizon: nil
        ),
        .init(
            title: "DevOps",
            systemImage: "wrench.and.screwdriver.fill",
            tint: .orange,
            id: "devops",
            horizon: nil
        ),
        .init(
            title: "Branch Graph",
            systemImage: "point.topleft.down.curvedto.point.bottomright.up",
            tint: .teal,
            id: "branch-graph",
            horizon: nil
        ),
        .init(
            title: "Compare",
            systemImage: "arrow.left.arrow.right",
            tint: .teal,
            id: "compare",
            horizon: nil
        ),
        .init(
            title: "Snippets",
            systemImage: "scissors",
            tint: .blue,
            id: "snippets",
            horizon: nil
        ),
    ]
}

struct GitLabProjectToolsSection: View {
    @Environment(\.providerManifest)
    private var providerManifest

    var body: some View {
        let servedTools =
            GitLabProjectTool.all.filter {
                maybe in
                maybe.horizon.map {
                    providerManifest.supports($0)
                } ?? true
            }
        DetailSection(title: "Tools") {
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible()),
                    count: 4
                ),
                spacing: 16
            ) {
                ForEach(
                    servedTools
                ) { tool in
                    NavigationLink {
                        GitLabProjectComingSoonView(
                            title: tool.title
                        )
                    } label: {
                        VStack(spacing: 6) {
                            Image(
                                systemName: tool
                                    .systemImage
                            )
                            .font(
                                .appHeadline.weight(
                                    .semibold
                                )
                            )
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(
                                tool.tint,
                                in: .rect(cornerRadius: 12)
                            )

                            Text(tool.title)
                                .font(.appCaption)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(
                        "project.tool.\(tool.id)"
                    )
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 10)
            .background(
                Color.secondary.opacity(0.06),
                in: .rect(cornerRadius: 16)
            )
        }
        .accessibilityIdentifier("project.tools")
    }
}

struct GitLabProjectComingSoonView: View {
    let title: String

    var body: some View {
        EmptyStateView(
            title: title,
            message: "This project tool isn’t available in this build yet.",
            systemImage: "hammer"
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appCanvas)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Branches list

struct GitLabProjectBranchListView: View {
    let project: Project
    let loader: any RepositoryBrowsing
    let accountID: GitLabAccountID
    let appSession: AppSession
    let canFollowPipelines: Bool

    @State private var model:
        RepositoryBranchesModel
    @State private var showsPaywall = false
    @State private var followFailure: String?

    @Environment(PipelineActivityTracker.self)
    private var tracker: PipelineActivityTracker?
    @Environment(ProEntitlementStore.self)
    private var proStore: ProEntitlementStore?

    init(
        project: Project,
        loader: any RepositoryBrowsing,
        accountID: GitLabAccountID,
        appSession: AppSession,
        canFollowPipelines: Bool = false
    ) {
        self.project = project
        self.loader = loader
        self.accountID = accountID
        self.appSession = appSession
        self.canFollowPipelines = canFollowPipelines
        _model = State(
            initialValue:
                RepositoryBranchesModel(
                    projectID: project.id,
                    defaultBranchName:
                        project.defaultBranch,
                    loader: loader
                )
        )
    }

    var body: some View {
        content
            .background(Color.appCanvas)
            .navigationTitle("Branches")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await refresh()
            }
            .task(id: ObjectIdentifier(model)) {
                await model.loadIfNeeded()
                await handleAuthenticationFailure()
            }
            .accessibilityIdentifier(
                "project.branches"
            )
            .alert(
                "Couldn’t follow branch",
                isPresented: Binding(
                    get: { followFailure != nil },
                    set: { if !$0 { followFailure = nil } }
                )
            ) {
                Button("OK") {
                    followFailure = nil
                }
            } message: {
                Text(followFailure ?? "")
            }
            .sheet(isPresented: $showsPaywall) {
                NavigationStack {
                    ProPaywallView(isSheet: true)
                }
                .presentationDragIndicator(.visible)
            }
    }

    private func subscription(
        for branch: RepositoryBranch
    ) -> PipelineSubscription {
        PipelineSubscription(
            accountID: accountID,
            projectID: project.id,
            projectPath: project.pathWithNamespace,
            ref: branch.name
        )
    }

    private func toggleFollow(_ branch: RepositoryBranch) {
        guard let tracker else {
            return
        }
        let subscription = subscription(for: branch)
        Task {
            if tracker.isSubscribed(subscription) {
                await tracker.unsubscribe(subscription)
                return
            }
            if let proStore, !proStore.hasLoadedEntitlements {
                await proStore.refreshEntitlements()
            }
            switch await tracker.subscribe(
                subscription,
                isProActive: proStore?.isProActive ?? false
            ) {
            case .started:
                break
            case .requiresPro:
                showsPaywall = true
            case .disabled:
                followFailure =
                    "Live Activities are turned off. Enable them for Git Mobile in Settings."
            case let .failed(message):
                followFailure = message
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoadingInitial {
            ScrollView {
                LoadingStateView(
                    message: "Loading branches"
                )
                .padding(20)
            }
        } else if
            model.items.isEmpty,
            let error = model.loadError
        {
            ContentStateScrollView {
                RetryStateView(
                    error: error
                ) {
                    Task {
                        await refresh()
                    }
                }
            }
        } else if
            model.items.isEmpty,
            model.hasLoaded
        {
            ContentStateScrollView {
                EmptyStateView(
                    title: "No branches",
                    message:
                        "This repository does not have any branches yet.",
                    systemImage:
                        "arrow.triangle.branch"
                )
            }
        } else {
            branchList
        }
    }

    private var branchList: some View {
        PlainList {
            ForEach(
                model
                    .sortedRepositoryBranches
            ) { branch in
                GitLabProjectBranchRow(
                    branch: branch,
                    isFollowed: followState(branch),
                    onToggleFollow: canFollowPipelines && tracker != nil
                        ? { toggleFollow(branch) }
                        : nil
                )
                    .task {
                        await model
                            .loadNextPageIfNeeded(
                                after: branch
                            )
                        await handleAuthenticationFailure()
                    }
            }

            if model.isLoadingNextPage {
                HStack {
                    Spacer()
                    ProgressView("Loading more…")
                        .font(.appFootnote)
                    Spacer()
                }
                .listRowBackground(Color.clear)
            } else if
                model.didFailNextPage,
                let error = model.loadError
            {
                InlineRetryRow(
                    title:
                        "Couldn’t load more branches",
                    error: error,
                    accessibilityIdentifier:
                        "project.branchesNextPageError"
                ) {
                    Task {
                        await model.retryNextPage()
                        await handleAuthenticationFailure()
                    }
                }
            }
        }
        .listStyle(.plain)
        .refreshable {
            await refresh()
        }
    }

    private func followState(_ branch: RepositoryBranch) -> Bool {
        tracker?.isSubscribed(subscription(for: branch)) ?? false
    }

    private func refresh() async {
        await model.refresh()
        await handleAuthenticationFailure()
    }

    private func handleAuthenticationFailure()
        async
    {
        guard
            let error =
                model.authenticationFailure
        else {
            return
        }
        await appSession
            .handleAuthenticationFailure(
                error,
                for: accountID
            )
    }
}

private struct GitLabProjectBranchRow: View {
    let branch: RepositoryBranch
    let isFollowed: Bool
    let onToggleFollow: (() -> Void)?

    var body: some View {
        row
            .swipeActions(edge: .trailing) {
                if let onToggleFollow {
                    Button(action: onToggleFollow) {
                        Label(
                            isFollowed ? "Unfollow" : "Follow",
                            systemImage: PipelineTrackingSymbol.name
                        )
                    }
                    .tint(isFollowed ? .gray : .accentColor)
                }
            }
            .contextMenu {
                if let onToggleFollow {
                    Button(action: onToggleFollow) {
                        Label(
                            isFollowed
                                ? "Stop following pipelines"
                                : "Follow pipelines on \(branch.name)",
                            systemImage: isFollowed
                                ? "checkmark"
                                : PipelineTrackingSymbol.name
                        )
                    }
                }
            }
    }

    private var row: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.branch")
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(branch.name)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if branch.isDefault {
                    Text("Default")
                        .font(.appCaption)
                        .foregroundStyle(.secondary)
                } else if branch.isProtected {
                    Text("Protected")
                        .font(.appCaption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            if isFollowed {
                Image(systemName: PipelineTrackingSymbol.name)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("Following pipelines")
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Tags list

struct GitLabProjectTagsView: View {
    let project: Project
    let loader: any RepositoryBrowsing
    let accountID: GitLabAccountID
    let appSession: AppSession

    @State private var model:
        RepositoryTagsModel

    init(
        project: Project,
        loader: any RepositoryBrowsing,
        accountID: GitLabAccountID,
        appSession: AppSession
    ) {
        self.project = project
        self.loader = loader
        self.accountID = accountID
        self.appSession = appSession
        _model = State(
            initialValue:
                RepositoryTagsModel(
                    projectID: project.id,
                    loader: loader
                )
        )
    }

    var body: some View {
        content
            .background(Color.appCanvas)
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await refresh()
            }
            .task(id: ObjectIdentifier(model)) {
                await model.loadIfNeeded()
                await handleAuthenticationFailure()
            }
            .accessibilityIdentifier("project.tags")
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoadingInitial {
            ScrollView {
                LoadingStateView(
                    message: "Loading tags"
                )
                .padding(20)
            }
        } else if
            model.items.isEmpty,
            let error = model.loadError
        {
            ContentStateScrollView {
                RetryStateView(
                    error: error
                ) {
                    Task {
                        await refresh()
                    }
                }
            }
        } else if
            model.items.isEmpty,
            model.hasLoaded
        {
            ContentStateScrollView {
                EmptyStateView(
                    title: "No tags",
                    message:
                        "This repository does not have any tags yet.",
                    systemImage: "ticket"
                )
            }
        } else {
            tagList
        }
    }

    private var tagList: some View {
        PlainList {
            ForEach(model.items) { tag in
                GitLabProjectTagRow(tag: tag)
                    .task {
                        await model
                            .loadNextPageIfNeeded(
                                after: tag
                            )
                        await handleAuthenticationFailure()
                    }
            }

            if model.isLoadingNextPage {
                HStack {
                    Spacer()
                    ProgressView("Loading more…")
                        .font(.appFootnote)
                    Spacer()
                }
                .listRowBackground(Color.clear)
            } else if
                model.didFailNextPage,
                let error = model.loadError
            {
                InlineRetryRow(
                    title:
                        "Couldn’t load more tags",
                    error: error,
                    accessibilityIdentifier:
                        "project.tagsNextPageError"
                ) {
                    Task {
                        await model.retryNextPage()
                        await handleAuthenticationFailure()
                    }
                }
            }
        }
        .listStyle(.plain)
        .refreshable {
            await refresh()
        }
    }

    private func refresh() async {
        await model.refresh()
        await handleAuthenticationFailure()
    }

    private func handleAuthenticationFailure()
        async
    {
        guard
            let error =
                model.authenticationFailure
        else {
            return
        }
        await appSession
            .handleAuthenticationFailure(
                error,
                for: accountID
            )
    }
}

private struct GitLabProjectTagRow: View {
    let tag: RepositoryTag

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "ticket")
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(tag.name)
                    .font(.appSubheadline.monospaced())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if
                    let message = tag.message?
                        .trimmingCharacters(
                            in: .whitespacesAndNewlines
                        ),
                    !message.isEmpty
                {
                    Text(message)
                        .font(.appCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if let commitDate = tag.commitDate {
                Text(RelativeTimeFormatter.string(from: commitDate))
                    .font(.appCaption)
                    .foregroundStyle(.secondary)
            }

            if let shortCommitID = tag.shortCommitID {
                Text(shortCommitID)
                    .font(.appCaption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
