import SwiftUI

struct GitLabPipelineDetailView: View {
    let loader: any GitLabPipelineLoading
    let accountID: GitLabAccountID
    let appSession: AppSession
    let apiAccess: GitLabAPIAccess
    let isAccountCurrent:
        @MainActor () -> Bool

    @State private var model:
        GitLabPipelineDetailModel
    @State private var actionModel:
        GitLabPipelineActionModel?
    @State private var expandedStageIDs:
        Set<String> = []
    @State private var
        didInitializeStageExpansion = false
    @Environment(\.scenePhase)
    private var scenePhase
    @Environment(\.gitLabJobTraceLoader)
    private var jobTraceLoader
    @Environment(\.gitLabPipelineActionService)
    private var actionService
    @Environment(\.providerManifest)
    private var providerManifest
    @Environment(PipelineActivityTracker.self)
    private var activityTracker: PipelineActivityTracker?
    @Environment(ProEntitlementStore.self)
    private var proStore: ProEntitlementStore?
    /// Stage asked for by a Live Activity link; set once the stages
    /// are known.
    @State private var focusedStageID: String?
    /// Job asked for by a `/-/jobs/<id>` deep link; its stage is
    /// expanded and the trace is pushed once at startup.
    @State private var pendingJobID: Int?
    @State private var requestedJobTrace: GitLabJobTraceContext?
    @State private var showsPaywall = false
    @State private var trackingFailure: String?

    init(
        route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        loader: any GitLabPipelineLoading,
        accountID: GitLabAccountID,
        appSession: AppSession,
        apiAccess: GitLabAPIAccess
    ) {
        self.init(
            route: route,
            cacheLifetime: cacheLifetime,
            loader: loader,
            accountID: accountID,
            appSession: appSession,
            apiAccess: apiAccess,
            isAccountCurrent: {
                appSession.activeAccountID
                    == accountID
            }
        )
    }

    init(
        route: GitLabPipelineRoute,
        cacheLifetime:
            GitLabPipelineCacheLifetime,
        loader: any GitLabPipelineLoading,
        accountID: GitLabAccountID,
        appSession: AppSession,
        apiAccess: GitLabAPIAccess,
        isAccountCurrent:
            @escaping @MainActor () -> Bool
    ) {
        self.loader = loader
        self.accountID = accountID
        self.appSession = appSession
        self.apiAccess = apiAccess
        self.isAccountCurrent =
            isAccountCurrent
        _model = State(
            initialValue:
                GitLabPipelineDetailModel(
                    accountID: accountID,
                    route: route,
                    cacheLifetime:
                        cacheLifetime,
                    loader: loader,
                    isAccountCurrent:
                        isAccountCurrent
                )
        )
        _pendingJobID = State(
            initialValue: route.focusJobID
        )
    }

    /// Deep link `/-/jobs/<id>`: expand the stage that contains the
    /// job, scroll to it, and open its trace once. Runs when the
    /// stages first load; if the job is not in this pipeline yet
    /// (still queued), keep waiting for the next stage update.
    private func focusJobAfterStagesLoad(
        _ jobID: Int
    ) {
        guard
            let stage = model.stages
                .first(where: { stage in
                    stage.rows.contains {
                        row in
                        if
                            case let .job(
                                job
                            ) = row.content
                        {
                            return job.id == jobID
                        }
                        return false
                    }
                })
        else {
            didInitializeStageExpansion = false
            return
        }
        didInitializeStageExpansion = true
        pendingJobID = nil
        expandedStageIDs = [stage.id]
        focusedStageID = stage.id
        guard
            let row = stage.rows
                .first(where: {
                    row in
                    if
                        case let .job(
                            job
                        ) = row.content
                    {
                        return job.id == jobID
                    }
                    return false
                }),
            let context = row.jobTraceContext(
                projectID:
                    model.route
                    .projectID
            )
        else {
            return
        }
        requestedJobTrace = context
    }

    var body: some View {
        ScrollViewReader { proxy in
            content
                .onChange(of: focusedStageID) { _, id in
                    guard let id else {
                        return
                    }
                    Task {
                        // Let the expanded rows lay out first.
                        try? await Task.sleep(for: .milliseconds(150))
                        withAnimation {
                            proxy.scrollTo(id, anchor: .top)
                        }
                    }
                }
        }
    }

    private var content: some View {
        PlainList {
            pipelineSection
            failureRows
            stageChipStrip
            stageRows
            testReportSection
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .navigationTitle(
            "Pipeline #\(model.pipeline?.iid ?? model.route.pipelineID)"
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(
                placement: .topBarTrailing
            ) {
                trackActivityControl
                pipelineActionControl

                if
                    let destination =
                        model.pipeline?
                        .safeWebURL
                {
                    ShareLink(
                        item: destination
                    ) {
                        Label(
                            "Share link",
                            systemImage:
                                "square.and.arrow.up"
                        )
                    }
                    .accessibilityIdentifier(
                        "pipelines.detail.share"
                    )

                    Link(
                        destination:
                            destination
                    ) {
                        ProviderLogoMark(
                            manifest: providerManifest
                        )
                    }
                    .accessibilityLabel(
                        "Open pipeline in \(providerManifest.displayName)"
                    )
                    .accessibilityIdentifier(
                        "pipelines.detail.openInGitLab"
                    )
                }
            }
        }
        .refreshable {
            await model.refresh()
            await handleAuthenticationFailure()
        }
        .task(id: scenePhase) {
            prepareActionModelIfNeeded()
            await model.runVisible(
                isSceneActive:
                    scenePhase == .active
            )
            await handleAuthenticationFailure()
        }
        .alert(
            actionModel?.confirmation?.title
                ?? "Confirm pipeline action",
            isPresented:
                actionConfirmationIsPresented,
            presenting:
                actionModel?.confirmation
        ) { confirmation in
            Button(
                confirmation.action.title,
                role:
                    confirmation.action
                    .consumesRunnerResources
                    == true
                    ? nil
                    : .destructive
            ) {
                Task {
                    await actionModel?
                        .confirm(
                            confirmation
                        )
                    await handleAuthenticationFailure()
                }
            }
            Button("Cancel", role: .cancel) {
                actionModel?
                    .dismissConfirmation()
            }
        } message: { confirmation in
            Text(
                confirmation.message
            )
        }
        .alert(
            "Couldn’t update pipeline",
            isPresented:
                actionFailureIsPresented
        ) {
            Button("OK") {
                actionModel?.dismissFailure()
            }
        } message: {
            Text(
                actionModel?
                    .failure?
                    .localizedDescription
                    ?? ""
            )
        }
        .alert(
            "Couldn’t track pipeline",
            isPresented: trackingFailureIsPresented
        ) {
            Button("OK") {
                trackingFailure = nil
            }
        } message: {
            Text(trackingFailure ?? "")
        }
        .sheet(isPresented: $showsPaywall) {
            NavigationStack {
                ProPaywallView(isSheet: true)
            }
            .presentationDragIndicator(.visible)
        }
        .onChange(of: model.pipeline) {
            syncActivity()
        }
        .onChange(of: model.stages) {
            syncActivity()
        }
        .onChange(
            of: model.stages.map(\.id),
            initial: true
        ) { _, stageIDs in
            expandedStageIDs
                .formIntersection(stageIDs)
            if
                let jobID = pendingJobID,
                !didInitializeStageExpansion
            {
                focusJobAfterStagesLoad(jobID)
                return
            }
            guard
                !didInitializeStageExpansion,
                let first = stageIDs.first
            else {
                return
            }
            didInitializeStageExpansion = true
            if
                let index = model.route.focusStageIndex,
                stageIDs.indices.contains(index)
            {
                expandedStageIDs = [stageIDs[index]]
                focusedStageID = stageIDs[index]
                return
            }
            expandedStageIDs.insert(first)
        }
        .sheet(
            item: $requestedJobTrace
        ) { context in
            GitLabJobTraceView(
                accountID: accountID,
                context: context,
                loader: jobTraceLoader,
                appSession: appSession,
                isAccountCurrent:
                    isAccountCurrent
            )
        }
        .onChange(
            of: model.authenticationFailure
        ) { _, error in
            guard let error else {
                return
            }
            Task {
                await appSession
                    .handleAuthenticationFailure(
                        error,
                        for: accountID
                    )
            }
        }
        .accessibilityIdentifier(
            "pipelines.detail.list"
        )
    }

    @ViewBuilder
    private var pipelineActionControl:
        some View
    {
        if actionModel?.isBusy == true {
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel(
                    "Updating pipeline"
                )
                .accessibilityIdentifier(
                    "pipelines.detail.action.progress"
                )
        } else if
            let actions =
                actionModel?.availablePipelineActions,
            let action = actions.first
        {
            if actions.count == 1 {
                Button {
                    actionModel?.request(action)
                } label: {
                    Image(
                        systemName:
                            action.systemImage
                    )
                }
                .accessibilityLabel(action.title)
                .accessibilityHint(
                    "Shows a confirmation before changing this pipeline."
                )
                .accessibilityIdentifier(
                    "pipelines.detail.action.\(action.rawValue)"
                )
            } else {
                // Providers with several run actions (GitHub: retry
                // failed jobs / re-run all) group them in one menu.
                Menu {
                    ForEach(actions, id: \.self) { action in
                        Button {
                            actionModel?.request(action)
                        } label: {
                            Label(
                                action.title,
                                systemImage:
                                    action.systemImage
                            )
                        }
                        .accessibilityIdentifier(
                            "pipelines.detail.action.\(action.rawValue)"
                        )
                    }
                } label: {
                    Image(
                        systemName:
                            action.systemImage
                    )
                }
                .accessibilityLabel("Pipeline actions")
                .accessibilityIdentifier(
                    "pipelines.detail.action.menu"
                )
            }
        }
    }

    @ViewBuilder
    private var pipelineSection: some View {
        switch model.pipelineState {
        case .idle, .loading:
            Section {
                loadingRow(
                    "Loading pipeline…"
                )
            }
        case let .failed(error):
            Section {
                InlineRetryRow(
                    title:
                        "Couldn’t load pipeline details",
                    error: error,
                    accessibilityIdentifier:
                        "pipelines.detail.loadError"
                ) {
                    Task {
                        await model.refresh()
                        await handleAuthenticationFailure()
                    }
                }
            }
        case let .loaded(pipeline):
            Section {
                if pipeline.status.rawValue
                    == "failed"
                {
                    retryFailedButton
                }
                GitLabPipelineHeader(
                    pipeline: pipeline,
                    jobs: model.stages
                        .flatMap(\.rows)
                )
            } footer: {
                if let note = trackingNote(for: pipeline) {
                    Text(note)
                        .font(.appFootnote)
                        .accessibilityIdentifier(
                            "pipelines.detail.track.note"
                        )
                }
            }
        }
    }

    private var activityKey: PipelineActivityTracker.Key {
        PipelineActivityTracker.Key(
            accountID: accountID,
            route: model.route.withoutFocus
        )
    }

    /// Short status under the header; only shown while tracking, and
    /// always says the activity updates only while the app is open.
    private func trackingNote(
        for pipeline: GitLabPipeline
    ) -> String? {
        guard
            providerManifest.supports(.pipelineTracking),
            let tracker = activityTracker
        else {
            return nil
        }
        if tracker.isTracking(activityKey) {
            return "Tracking on Lock Screen. Updates while the app is open."
        }
        guard
            let subscription = tracker.subscriptions(
                covering: pipeline,
                accountID: accountID
            ).first
        else {
            return nil
        }
        return "Following \(subscription.ref.map { "all on \($0)" } ?? "the project"). New pipelines are picked up while the app is open."
    }

    private var trackingFailureIsPresented: Binding<Bool> {
        Binding {
            trackingFailure != nil
        } set: { isPresented in
            if !isPresented {
                trackingFailure = nil
            }
        }
    }

    /// Pin the pipeline to the Lock Screen and Dynamic Island, or follow
    /// its branch or project (Pro).
    @ViewBuilder
    private var trackActivityControl: some View {
        if
            providerManifest.supports(.pipelineTracking),
            let pipeline = model.pipeline
        {
            GitLabPipelineTrackingMenu(
                accountID: accountID,
                route: model.route.withoutFocus,
                pipeline: pipeline,
                stages: model.stages,
                loader: loader
            ) { result in
                switch result {
                case .started:
                    break
                case .requiresPro:
                    showsPaywall = true
                case .disabled:
                    trackingFailure =
                        "Live Activities are turned off. Enable them for Git Mobile in Settings."
                case let .failed(message):
                    trackingFailure = message
                }
            }
        }
    }

    /// Pushes what this screen just loaded into a running activity
    /// and restarts a finished one after Retry.
    private func syncActivity() {
        guard
            let tracker = activityTracker,
            let pipeline = model.pipeline
        else {
            return
        }
        let key = activityKey
        let stages = model.stages
        Task {
            await tracker.pipelineDidChange(
                key,
                pipeline: pipeline,
                stages: stages
            )
        }
    }

    @ViewBuilder
    private var retryFailedButton:
        some View
    {
        if let retry = actionModel?
            .availablePipelineActions
            .first(where: {
                $0 == .retryPipeline
            })
        {
            Button {
                actionModel?.request(retry)
            } label: {
                HStack(spacing: 8) {
                    Image(
                        systemName:
                            retry.systemImage
                    )
                    Text(retry.title)
                        .font(
                            .appBody.weight(.semibold)
                        )
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 40)
            }
            .buttonStyle(.glass)
            .tint(.red)
            .disabled(
                actionModel?.isBusy == true
            )
            .accessibilityIdentifier(
                "pipelines.detail.retryFailed"
            )
        }
    }

    /// Horizontal strip of aggregated
    /// stage chips: `prepare 1/1 › checks 3/3`.
    @ViewBuilder
    private var stageChipStrip: some View {
        if !model.stages.isEmpty {
            Section {
                ScrollView(
                    .horizontal,
                    showsIndicators: false
                ) {
                    HStack(spacing: 6) {
                        ForEach(model.stages) {
                            stage in
                            GitLabPipelineStageChip(
                                stage: stage
                            )
                        }
                    }
                    .padding(.vertical, 1)
                }
                .accessibilityIdentifier(
                    "pipelines.detail.stageChips"
                )
            }
        }
    }

    /// Test report section: suite cards
    /// plus failed cases, with a fallback
    /// to failed jobs when the instance
    /// does not expose test reports.
    @ViewBuilder
    private var testReportSection: some View {
        switch model.testReportState {
        case .idle:
            EmptyView()
        case .loading:
            Section {
                loadingRow("Loading tests…")
            }
        case let .failed(error):
            Section {
                InlineRetryRow(
                    title:
                        "Couldn’t load test report",
                    error: error,
                    accessibilityIdentifier:
                        "pipelines.detail.testReportError"
                ) {
                    Task {
                        await model.retryTestReport()
                        await handleAuthenticationFailure()
                    }
                }
            }
        case .unavailable:
            failedJobsSection(
                title: "Failed jobs"
            )
        case let .loaded(report):
            if report.failureCount > 0 {
                testReportSectionLoaded(
                    report
                )
                failedJobsSection(
                    title: "Failed jobs"
                )
            } else {
                testReportSectionPassed(
                    report
                )
            }
        }
    }

    private func testReportSectionLoaded(
        _ report:
            GitLabPipelineTestReport
    ) -> some View {
        Section {
            ForEach(report.suites) { suite in
                VStack(
                    alignment: .leading,
                    spacing: 6
                ) {
                    HStack(spacing: 8) {
                        Text(suite.name)
                            .font(
                                .appBody.weight(
                                    .semibold
                                )
                            )
                            .lineLimit(1)
                        Spacer()
                        if suite.failedCount > 0 {
                            Text(
                                "\(suite.failedCount) failed"
                            )
                            .font(.appCaption)
                            .foregroundStyle(.red)
                        }
                    }

                    ForEach(suite.failedCases) {
                        testCase in
                        HStack(
                            alignment: .top,
                            spacing: 8
                        ) {
                            Image(
                                systemName:
                                    "xmark.octagon.fill"
                            )
                            .font(.appCaption)
                            .foregroundStyle(.red)
                            .accessibilityHidden(
                                true
                            )

                            VStack(
                                alignment: .leading,
                                spacing: 1
                            ) {
                                Text(testCase.name)
                                    .font(.appCaption)
                                    .lineLimit(2)
                                if
                                    let className =
                                        testCase
                                        .className
                                {
                                    Text(className)
                                        .font(.appCaption)
                                        .foregroundStyle(
                                            .tertiary
                                        )
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text(
                "Tests · \(report.failureCount) failed"
            )
        }
    }

    private func testReportSectionPassed(
        _ report:
            GitLabPipelineTestReport
    ) -> some View {
        Section {
            HStack(spacing: 8) {
                Image(
                    systemName:
                        "checkmark.circle.fill"
                )
                .font(.appBody)
                .foregroundStyle(.green)
                .accessibilityHidden(true)

                Text(
                    "\(report.totalCount) tests passed"
                        + (report
                            .totalTime
                            .flatMap {
                                DurationFormatter
                                    .string(
                                        seconds: $0
                                    )
                            }
                            .map { " in \($0)" }
                            ?? "")
                )
                .font(.appBody)
            }
        } header: {
            Text("Tests")
        }
        .accessibilityIdentifier(
            "pipelines.detail.testsPassed"
        )
    }

    @ViewBuilder
    private func failedJobsSection(
        title: String
    ) -> some View {
        let failedRows = model.stages
            .flatMap(\.rows)
            .filter {
                $0.status.rawValue == "failed"
            }
        if !failedRows.isEmpty {
            Section {
                ForEach(failedRows) { row in
                    pipelineRow(row)
                }
            } header: {
                Text(title)
            }
        }
    }

    @ViewBuilder
    private var failureRows: some View {
        if let error =
            model.pipelineRefreshError
        {
            Section {
                InlineRetryRow(
                    title:
                        "Couldn’t refresh pipeline details",
                    error: error,
                    accessibilityIdentifier:
                        "pipelines.detail.refreshError"
                ) {
                    Task {
                        await model.refresh()
                        await handleAuthenticationFailure()
                    }
                }
            }
        }

        if
            !model.jobs.didFailNextPage,
            let error = model.jobs.loadError
        {
            Section {
                InlineRetryRow(
                    title:
                        model.jobs.items.isEmpty
                        ? "Couldn’t load jobs"
                        : "Couldn’t refresh jobs",
                    error: error,
                    accessibilityIdentifier:
                        "pipelines.detail.jobsError"
                ) {
                    Task {
                        await model.refresh()
                        await handleAuthenticationFailure()
                    }
                }
            }
        }

        if
            !model.triggerJobs
                .didFailNextPage,
            let error =
                model.triggerJobs.loadError
        {
            Section {
                InlineRetryRow(
                    title:
                        model.triggerJobs.items
                        .isEmpty
                        ? "Child pipelines unavailable"
                        : "Couldn’t refresh child pipelines",
                    error: error,
                    accessibilityIdentifier:
                        "pipelines.detail.triggerJobsError"
                ) {
                    Task {
                        await model.refresh()
                        await handleAuthenticationFailure()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var stageRows: some View {
        if
            model.stages.isEmpty,
            (
                model.jobs.isLoadingInitial
                    || model.triggerJobs
                    .isLoadingInitial
                    || model
                    .isProjectingStages
            )
        {
            Section {
                loadingRow("Loading jobs…")
            }
        } else if
            model.stages.isEmpty,
            model.jobs.hasLoaded,
            model.triggerJobs.hasLoaded,
            model.jobs.loadError == nil,
            model.triggerJobs.loadError
                == nil
        {
            Section {
                EmptyStateView(
                    title: "No jobs",
                    message:
                        "This pipeline has no jobs.",
                    gitLabIcon: .job
                )
                .accessibilityIdentifier(
                    "pipelines.detail.empty"
                )
            }
        } else {
            ForEach(model.stages) {
                stage in
                stageSection(stage)
            }
        }

        if
            model.jobs.isLoadingNextPage
                || model.triggerJobs
                .isLoadingNextPage
        {
            Section {
                loadingRow("Loading more jobs…")
            }
        }

        if
            model.jobs.didFailNextPage,
            let error = model.jobs.loadError
        {
            Section {
                InlineRetryRow(
                    title:
                        "Couldn’t load more jobs",
                    error: error,
                    accessibilityIdentifier:
                        "pipelines.detail.jobsNextPageError"
                ) {
                    Task {
                        await model
                            .retryJobsNextPage()
                        await handleAuthenticationFailure()
                    }
                }
            }
        }

        if
            model.triggerJobs
                .didFailNextPage,
            let error =
                model.triggerJobs.loadError
        {
            Section {
                InlineRetryRow(
                    title:
                        "Couldn’t load more child pipelines",
                    error: error,
                    accessibilityIdentifier:
                        "pipelines.detail.triggerJobsNextPageError"
                ) {
                    Task {
                        await model
                            .retryTriggerJobsNextPage()
                        await handleAuthenticationFailure()
                    }
                }
            }
        }
    }

    private func stageSection(
        _ stage: GitLabPipelineStage
    ) -> some View {
        Section {
            if expandedStageIDs.contains(
                stage.id
            ) {
                ForEach(stage.rows) { row in
                    pipelineRow(row)
                        .task {
                            await paginate(
                                after: row
                            )
                        }
                }
            }
        } header: {
            Button {
                if expandedStageIDs
                    .contains(stage.id)
                {
                    expandedStageIDs.remove(
                        stage.id
                    )
                } else {
                    expandedStageIDs.insert(
                        stage.id
                    )
                }
            } label: {
                HStack(spacing: 8) {
                    Text(stage.name)
                        .font(
                            .appHeadline
                                .weight(.semibold)
                        )
                        .foregroundStyle(.primary)

                    Text(
                        "\(stage.rows.count)"
                    )
                    .font(
                        .subheadline
                            .monospacedDigit()
                    )
                    .foregroundStyle(.secondary)

                    Spacer()

                    if stage.hasAnimatingRows {
                        ProgressView()
                            .controlSize(.mini)
                            .accessibilityHidden(true)
                    } else if stage
                        .hasWaitingRows
                    {
                        Image(
                            systemName: "hourglass"
                        )
                        .font(
                            .appCaption.weight(
                                .semibold
                            )
                        )
                        .foregroundStyle(
                            Color.accentColor
                        )
                        .frame(width: 20)
                        .accessibilityHidden(true)
                    }

                    Image(
                        systemName:
                            expandedStageIDs
                            .contains(stage.id)
                            ? "chevron.up"
                            : "chevron.down"
                    )
                    .font(.appBody.weight(.bold))
                    .foregroundStyle(.primary)
                    .frame(
                        width: 32,
                        height: 32
                    )
                    .background(
                        .fill.tertiary,
                        in: .circle
                    )
                    .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .textCase(nil)
            .id(stage.id)
            .accessibilityLabel(
                "\(stage.name), \(stage.rows.count) jobs"
            )
            .accessibilityValue(
                stageAccessibilityValue(
                    stage
                )
            )
            .accessibilityHint(
                expandedStageIDs
                    .contains(stage.id)
                ? "Collapses this stage."
                : "Expands this stage."
            )
            .accessibilityIdentifier(
                "pipelines.detail.stage.\(stage.id)"
            )
        }
    }

    private func stageAccessibilityValue(
        _ stage: GitLabPipelineStage
    ) -> String {
        var values = [
            expandedStageIDs
                .contains(stage.id)
                ? "Expanded"
                : "Collapsed"
        ]
        if stage.hasAnimatingRows {
            values.append("In progress")
        } else if stage.hasWaitingRows {
            values.append("Waiting")
        }
        return values.joined(separator: ", ")
    }

    @ViewBuilder
    private func pipelineRow(
        _ row: GitLabPipelineStageRow
    ) -> some View {
        switch row.content {
        case let .job(job):
            if
                let context =
                    row.jobTraceContext(
                        projectID:
                            model.route
                            .projectID
                    )
            {
                HStack(spacing: 8) {
                    NavigationLink {
                        GitLabJobTraceView(
                            accountID:
                                accountID,
                            context: context,
                            loader:
                                jobTraceLoader,
                            appSession:
                                appSession,
                            isAccountCurrent:
                                isAccountCurrent
                        )
                    } label: {
                        GitLabPipelineJobRow(
                            row: row
                        )
                    }

                    jobActionControl(
                        job
                    )
                }
            } else {
                HStack(spacing: 8) {
                    GitLabPipelineJobRow(
                        row: row
                    )

                    jobActionControl(
                        job
                    )
                }
            }
        case let .triggerJob(triggerJob):
            if
                let downstreamRoute =
                    triggerJob
                    .downstreamRoute,
                let downstreamPipeline =
                    triggerJob
                    .downstreamPipeline
            {
                HStack(spacing: 8) {
                    NavigationLink {
                        GitLabPipelineDetailView(
                            route:
                                downstreamRoute,
                            cacheLifetime:
                                downstreamPipeline
                                .detailCacheLifetime,
                            loader: loader,
                                accountID:
                                    accountID,
                                appSession:
                                    appSession,
                                apiAccess:
                                    apiAccess,
                                isAccountCurrent:
                                isAccountCurrent
                        )
                    } label: {
                        GitLabPipelineJobRow(
                            row: row
                        )
                    }

                    triggerJobActionControl(
                        triggerJob
                    )
                }
            } else {
                HStack(spacing: 8) {
                    GitLabPipelineJobRow(
                        row: row
                    )

                    if
                        let destination =
                            triggerJob
                            .downstreamPipeline?
                            .safeWebURL
                    {
                        Link(
                            destination:
                                destination
                        ) {
                            GitLabLogoMark()
                        }
                        .accessibilityLabel(
                            "Open child pipeline in GitLab"
                        )
                    }

                    triggerJobActionControl(
                        triggerJob
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func jobActionControl(
        _ job: GitLabPipelineJob
    ) -> some View {
        if
            let action =
                actionModel?
                .availableJobActions(
                    for: job
                )
                .first
        {
            pipelineActionButton(
                action: action,
                resourceName: job.name,
                accessibilityIdentifier:
                    "pipelines.detail.job.\(job.id).action.\(action.rawValue)"
            ) {
                actionModel?.request(
                    action,
                    job: job
                )
            }
        }
    }

    @ViewBuilder
    private func triggerJobActionControl(
        _ triggerJob:
            GitLabPipelineTriggerJob
    ) -> some View {
        if
            let action =
                actionModel?
                .availableTriggerJobActions(
                    for: triggerJob
                )
                .first
        {
            pipelineActionButton(
                action: action,
                resourceName:
                    triggerJob.name,
                accessibilityIdentifier:
                    "pipelines.detail.triggerJob.\(triggerJob.id).action.\(action.rawValue)"
            ) {
                actionModel?.request(
                    action,
                    triggerJob: triggerJob
                )
            }
        }
    }

    private func pipelineActionButton(
        action: GitLabPipelineActionKind,
        resourceName: String,
        accessibilityIdentifier: String,
        request: @escaping () -> Void
    ) -> some View {
        Button(action: request) {
            Image(
                systemName:
                    action.systemImage
            )
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .frame(
            minWidth: 44,
            minHeight: 44
        )
        .disabled(
            actionModel?.isBusy == true
        )
        .accessibilityLabel(
            "\(action.title), \(resourceName)"
        )
        .accessibilityHint(
            "Shows a confirmation before changing this pipeline job."
        )
        .accessibilityIdentifier(
            accessibilityIdentifier
        )
    }

    private var actionConfirmationIsPresented:
        Binding<Bool>
    {
        Binding {
            actionModel?.confirmation != nil
        } set: { isPresented in
            if !isPresented {
                actionModel?
                    .dismissConfirmation()
            }
        }
    }

    private var actionFailureIsPresented:
        Binding<Bool>
    {
        Binding {
            actionModel?.failure != nil
        } set: { isPresented in
            if !isPresented {
                actionModel?.dismissFailure()
            }
        }
    }

    private func prepareActionModelIfNeeded() {
        guard actionModel == nil else {
            return
        }
        let detailModel = model
        actionModel =
            GitLabPipelineActionModel(
                accountID: accountID,
                route: detailModel.route,
                // Providers without pipeline actions get a
                // read-only model, so no Retry/Cancel/Play shows.
                apiAccess: providerManifest.supports(
                    .pipelineActions
                ) ? apiAccess : .readOnly,
                capabilities: actionService.capabilities,
                service: actionService,
                traceStore:
                    appSession
                    .jobTraceStore,
                isAccountCurrent:
                    isAccountCurrent,
                currentPipeline: {
                    detailModel.pipeline
                },
                currentJobs: {
                    detailModel.jobs.items
                },
                currentTriggerJobs: {
                    detailModel
                        .triggerJobs.items
                },
                reconcilePipeline: {
                    detailModel
                        .reconcileActionPipeline(
                            $0
                        )
                },
                reconcileJob: {
                    await detailModel
                        .reconcileActionJob($0)
                },
                reconcileTriggerJob: {
                    await detailModel
                        .reconcileActionTriggerJob(
                            $0
                        )
                },
                refresh: {
                    await detailModel
                        .refresh()
                }
            )
    }

    private func paginate(
        after row:
            GitLabPipelineStageRow
    ) async {
        switch row.content {
        case let .job(job):
            await model
                .loadNextJobsPageIfNeeded(
                    after: job
                )
        case let .triggerJob(job):
            await model
                .loadNextTriggerJobsPageIfNeeded(
                    after: job
                )
        }
        await handleAuthenticationFailure()
    }

    private func loadingRow(
        _ title: String
    ) -> some View {
        HStack {
            Spacer()
            ProgressView(title)
                .font(.appFootnote)
            Spacer()
        }
    }

    private func handleAuthenticationFailure()
        async
    {
        guard
            let error =
                actionModel?
                .authenticationFailure
                ?? model
                .authenticationFailure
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
