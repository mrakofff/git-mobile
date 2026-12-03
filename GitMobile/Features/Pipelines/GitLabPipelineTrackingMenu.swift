import SwiftUI

/// Toolbar menu on the pipeline detail: follow this pipeline on the Lock
/// Screen, or follow every pipeline of its branch or project (Pro).
/// Updates come from the running app; with the update relay configured
/// the Lock Screen card keeps refreshing in the background too (the
/// app sets up a Git host webhook that feeds the relay).
struct GitLabPipelineTrackingMenu: View {
    let accountID: GitLabAccountID
    /// Route without a stage focus.
    let route: GitLabPipelineRoute
    let pipeline: GitLabPipeline
    let stages: [GitLabPipelineStage]
    let loader: any GitLabPipelineLoading
    let onStartResult: (PipelineActivityTracker.StartResult) -> Void

    @Environment(PipelineActivityTracker.self)
    private var tracker: PipelineActivityTracker?
    @Environment(ProEntitlementStore.self)
    private var proStore: ProEntitlementStore?
    @Environment(\.pipelineRelayDescriptors)
    private var relayDescriptors

    private var key: PipelineActivityTracker.Key {
        PipelineActivityTracker.Key(accountID: accountID, route: route)
    }

    private var projectPath: String {
        PipelineActivityStateMapper.attributes(for: pipeline)
            .projectPath
    }

    private func subscription(
        ref: String?
    ) -> PipelineSubscription {
        PipelineSubscription(
            accountID: accountID,
            projectID: route.projectID,
            projectPath: projectPath,
            ref: ref
        )
    }

    var body: some View {
        if let tracker {
            let isTracking = tracker.isTracking(key)
            let isFollowed = !tracker.subscriptions(
                covering: pipeline,
                accountID: accountID
            ).isEmpty
            Menu {
                Button {
                    toggleThisPipeline(tracker)
                } label: {
                    Label(
                        "This pipeline",
                        systemImage: isTracking
                            ? "checkmark"
                            : PipelineTrackingSymbol.name
                    )
                }
                .disabled(
                    !isTracking && !pipeline.status.isActivelyChanging
                )
                subscriptionButton(
                    tracker,
                    title: "All on \(pipeline.ref)",
                    systemImage: "arrow.triangle.branch",
                    subscription: subscription(ref: pipeline.ref)
                )
                subscriptionButton(
                    tracker,
                    title: "All in project",
                    systemImage: "folder",
                    subscription: subscription(ref: nil)
                )
            } label: {
                Image(systemName: PipelineTrackingSymbol.name)
                    .foregroundStyle(
                        isTracking || isFollowed
                            ? Color.accentColor
                            : Color.primary
                    )
            }
            .accessibilityLabel("Track on Lock Screen")
            .accessibilityHint(
                "Shows live status. Updates while the app is open."
            )
            .accessibilityIdentifier("pipelines.detail.track")
        }
    }

    private func subscriptionButton(
        _ tracker: PipelineActivityTracker,
        title: String,
        systemImage: String,
        subscription: PipelineSubscription
    ) -> some View {
        let isOn = tracker.isSubscribed(subscription)
        return Button {
            Task {
                if isOn {
                    await tracker.unsubscribe(subscription)
                } else {
                    await refreshEntitlementsIfNeeded()
                    onStartResult(
                        await tracker.subscribe(
                            subscription,
                            isProActive: proStore?.isProActive ?? false
                        )
                    )
                }
            }
        } label: {
            Label(title, systemImage: isOn ? "checkmark" : systemImage)
        }
    }

    private func toggleThisPipeline(_ tracker: PipelineActivityTracker) {
        let key = key
        let accountID = accountID
        let route = route
        let loader = loader
        let pipeline = pipeline
        let stages = stages
        let relayDescriptor = relayDescriptors.descriptor(route)
        Task {
            if tracker.isTracking(key) {
                await tracker.stop(key)
                return
            }
            await refreshEntitlementsIfNeeded()
            onStartResult(
                await tracker.start(
                    key,
                    pipeline: pipeline,
                    stages: stages,
                    isProActive: proStore?.isProActive ?? false,
                    relayDescriptor: relayDescriptor
                ) {
                    PipelineDetailActivitySource(
                        accountID: accountID,
                        route: route,
                        loader: loader
                    )
                }
            )
        }
    }

    private func refreshEntitlementsIfNeeded() async {
        if let proStore, !proStore.hasLoadedEntitlements {
            await proStore.refreshEntitlements()
        }
    }
}
