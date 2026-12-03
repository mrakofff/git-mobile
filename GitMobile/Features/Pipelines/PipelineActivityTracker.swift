import ActivityKit
import Foundation
import Observation
import UIKit

/// What a tracked pipeline looks like after one fetch.
nonisolated enum PipelineActivityFetchResult: Sendable {
    case snapshot(GitLabPipeline, [GitLabPipelineStage])
    /// The session is no longer valid; stop tracking.
    case authenticationFailed
    /// Network or API hiccup; keep the activity and try again.
    case failed
}

/// Where the tracker gets fresh pipeline data while the app is alive.
@MainActor
protocol PipelineActivitySource {
    func fetch() async -> PipelineActivityFetchResult
}

/// The ActivityKit calls the tracker needs, so the tracking rules can
/// be tested without a real Live Activity.
@MainActor
protocol PipelineActivityHosting {
    var areActivitiesEnabled: Bool { get }
    /// Returns a handle to the new activity, including its push-token
    /// stream when `wantsPushToken` is satisfied. Activities created
    /// while a relay client is configured use `pushType: .token` so the
    /// process gets a push token even while backgrounded; hosts that
    /// cannot provide one run token-free.
    func request(
        attributes: PipelineActivityAttributes,
        state: PipelineActivityAttributes.ContentState,
        staleDate: Date?,
        wantsPushToken: Bool
    ) throws -> PipelineActivityHandle?
    func update(
        id: String,
        state: PipelineActivityAttributes.ContentState,
        staleDate: Date?
    ) async
    func end(
        id: String,
        state: PipelineActivityAttributes.ContentState?,
        dismissal: PipelineActivityDismissal
    ) async
    func endAll() async
}

nonisolated enum PipelineActivityDismissal: Equatable, Sendable {
    case immediate
    case after(TimeInterval)
}

/// A started Live Activity without exposing ActivityKit to callers:
/// identity plus the push-token stream (`pushType: .token` hosts only;
/// token-free hosts yield an empty stream).
nonisolated struct PipelineActivityHandle: Sendable {
    let id: String
    let attributes: PipelineActivityAttributes
    var pushTokens: AsyncStream<Data>
}

/// Starts, updates and ends Live Activities for pipelines the user
/// chose to track (Pro). Updates come from the running app only; with
/// no push backend an activity goes stale on the lock screen once the
/// app is suspended, and refreshes the next time it is opened.
@MainActor
@Observable
final class PipelineActivityTracker {
    struct Key: Hashable, Sendable {
        let accountID: GitLabAccountID
        let route: GitLabPipelineRoute
    }

    enum StartResult: Equatable {
        case started
        /// Pro is required; the caller shows the paywall.
        case requiresPro
        /// Live Activities are turned off in Settings.
        case disabled
        case failed(String)
    }

    /// Simultaneous tracked pipelines. iOS caps an app at a handful of
    /// activities, and finished ones linger on the lock screen, so a
    /// lower app-side cap keeps starts from failing: the oldest
    /// tracking (finished ones first) is replaced by the new one.
    static let maxConcurrent = 3
    static let finishedLinger: TimeInterval = 15 * 60

    private enum Phase {
        case tracking
        case finished
    }

    private struct Entry {
        var activityID: String
        var phase: Phase
        let order: Int
        let makeSource: @MainActor () -> any PipelineActivitySource
        let source: any PipelineActivitySource
        /// Set when a subscription started this activity.
        let subscriptionID: String?
        /// Present when the pipeline's provider supports the relay;
        /// the tracker hands it to the coordinator together with the
        /// requested activity.
        let relayDescriptor: PipelineActivityRelayDescriptor?
        var task: Task<Void, Never>?
        var isPolling = false
    }

    /// What the signed-in shell hands over for an account so
    /// subscriptions can look up and follow its pipelines.
    private struct Binding {
        let makeSource:
            @MainActor (GitLabPipelineRoute) -> any PipelineActivitySource
        let makeRelayDescriptor:
            @MainActor (GitLabPipelineRoute)
            -> PipelineActivityRelayDescriptor?
        let finder: (any GitLabProjectPipelineFinding)?
    }

    private var entries: [Key: Entry] = [:]
    private(set) var subscriptions: [PipelineSubscription] = []
    /// Pro state, read on every subscription sweep so a lapsed
    /// subscription stops starting activities.
    @ObservationIgnored var isProActive: @MainActor () -> Bool = {
        false
    }
    @ObservationIgnored private var bindings:
        [GitLabAccountID: Binding] = [:]
    @ObservationIgnored private var subscriptionTask: Task<Void, Never>?
    @ObservationIgnored private var isSweeping = false
    @ObservationIgnored private var nextOrder = 0
    @ObservationIgnored private let host: any PipelineActivityHosting
    @ObservationIgnored private let store: any PipelineSubscriptionStoring
    @ObservationIgnored private let relayCoordinator:
        PipelineActivityRelayCoordinator
    @ObservationIgnored private let pollInterval: Duration
    @ObservationIgnored private let subscriptionInterval: Duration
    @ObservationIgnored private let staleAfter: TimeInterval
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private let isForeground: @MainActor () -> Bool

    init(
        host: any PipelineActivityHosting =
            ActivityKitPipelineActivityHost(),
        store: any PipelineSubscriptionStoring =
            UserDefaultsPipelineSubscriptionStore(),
        relayCoordinator: PipelineActivityRelayCoordinator =
            PipelineActivityRelayCoordinator(
                client: RelayConfiguration.baseURL().map {
                    RelayClient(baseURL: $0)
                },
                environment: RelayEnvironment.current(
                    isDebugConfiguration: PipelineActivityTracker
                        .isDebugBuild
                )
            ),
        pollInterval: Duration = .seconds(15),
        subscriptionInterval: Duration = .seconds(30),
        staleAfter: TimeInterval = 90,
        now: @escaping @MainActor () -> Date = { Date() },
        isForeground: @escaping @MainActor () -> Bool = {
            UIApplication.shared.applicationState == .active
        }
    ) {
        self.host = host
        self.store = store
        self.relayCoordinator = relayCoordinator
        self.pollInterval = pollInterval
        self.subscriptionInterval = subscriptionInterval
        self.staleAfter = staleAfter
        self.now = now
        self.isForeground = isForeground
        subscriptions = store.load()
    }

    private static var isDebugBuild: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }

    func isTracking(_ key: Key) -> Bool {
        entries[key]?.phase == .tracking
    }

    /// Starts tracking `pipeline`. `makeSource` is called once per
    /// activity (and again if Retry restarts it) and supplies the
    /// polling data. `relayDescriptor` (optional) lets the provider
    /// hand the relay the tracking target and the webhook service.
    func start(
        _ key: Key,
        pipeline: GitLabPipeline,
        stages: [GitLabPipelineStage],
        isProActive: Bool,
        subscriptionID: String? = nil,
        relayDescriptor: PipelineActivityRelayDescriptor? = nil,
        makeSource:
            @escaping @MainActor () -> any PipelineActivitySource
    ) async -> StartResult {
        guard isProActive else {
            return .requiresPro
        }
        guard host.areActivitiesEnabled else {
            return .disabled
        }
        guard pipeline.status.isActivelyChanging else {
            return .failed("This pipeline has already finished.")
        }
        if let existing = entries[key] {
            if existing.phase == .tracking {
                return .started
            }
            await remove(key, dismissal: .immediate)
        }
        await makeRoom()

        let attributes =
            PipelineActivityStateMapper.attributes(for: pipeline)
        do {
            let wantsPushToken =
                relayDescriptor != nil && relayCoordinator.isConfigured
            RelayLog.log(
                "activity request pushType=\(wantsPushToken ? "token" : "none") "
                    + "descriptor=\(relayDescriptor != nil) "
                    + "relayConfigured=\(relayCoordinator.isConfigured)"
            )
            let activity = try host.request(
                attributes: attributes,
                state: PipelineActivityStateMapper.contentState(
                    pipeline: pipeline,
                    stages: stages,
                    now: now()
                ),
                staleDate: staleDate(),
                wantsPushToken: wantsPushToken
            )
            let id = activity?.id ?? ""
            if let activity, let relayDescriptor {
                relayCoordinator.observe(activity, descriptor: relayDescriptor)
            }

            nextOrder += 1
            entries[key] = Entry(
                activityID: id,
                phase: .tracking,
                order: nextOrder,
                makeSource: makeSource,
                source: makeSource(),
                subscriptionID: subscriptionID,
                relayDescriptor: relayDescriptor
            )
            startPolling(key)
            return .started
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    func stop(_ key: Key) async {
        await remove(key, dismissal: .immediate)
    }

    /// Fresh data the detail screen already has. Updates a running
    /// activity right away, finishes it through a fresh fetch, and
    /// restarts a finished one when the pipeline is running again
    /// (Retry).
    func pipelineDidChange(
        _ key: Key,
        pipeline: GitLabPipeline,
        stages: [GitLabPipelineStage]
    ) async {
        guard let entry = entries[key] else {
            return
        }
        switch entry.phase {
        case .tracking:
            if pipeline.status.isActivelyChanging {
                await apply(
                    key,
                    pipeline: pipeline,
                    stages: stages
                )
            } else {
                // The screen sets the pipeline before it re-projects
                // the stages, so these stages can still be the old
                // ones. Finish from a consistent fetch instead.
                await pollOnce(key)
            }
        case .finished:
            guard pipeline.status.isActivelyChanging else {
                return
            }
            await restart(
                key,
                entry: entry,
                pipeline: pipeline,
                stages: stages
            )
        }
    }

    /// The app came back to the foreground: refresh right away instead
    /// of waiting for the next poll.
    func refreshAll() {
        for key in entries.keys where isTracking(key) {
            Task { await pollOnce(key) }
        }
        Task { await sweepSubscriptions() }
    }

    /// Activities outlive the process but cannot be refreshed after a
    /// relaunch, so a fresh launch clears them.
    func endLeftoverActivities() async {
        await host.endAll()
    }

    // MARK: - Subscriptions

    /// Called by the signed-in shell: from now on the account's
    /// subscriptions can be followed while the app is open.
    /// `makeRelayDescriptor` gives subscription-spawned activities the
    /// provider's relay recipe (nil = provider has none).
    func register(
        accountID: GitLabAccountID,
        makeSource:
            @escaping @MainActor (GitLabPipelineRoute)
            -> any PipelineActivitySource,
        makeRelayDescriptor:
            @escaping @MainActor (GitLabPipelineRoute)
            -> PipelineActivityRelayDescriptor? = { _ in nil },
        finder: (any GitLabProjectPipelineFinding)?
    ) {
        bindings[accountID] = Binding(
            makeSource: makeSource,
            makeRelayDescriptor: makeRelayDescriptor,
            finder: finder
        )
        startSubscriptionPolling()
    }

    func isSubscribed(_ subscription: PipelineSubscription) -> Bool {
        subscriptions.contains { $0.id == subscription.id }
    }

    /// Subscriptions that cover a pipeline, for the detail screen.
    func subscriptions(
        covering pipeline: GitLabPipeline,
        accountID: GitLabAccountID
    ) -> [PipelineSubscription] {
        subscriptions.filter {
            $0.accountID == accountID && $0.matches(pipeline)
        }
    }

    func subscribe(
        _ subscription: PipelineSubscription,
        isProActive: Bool
    ) async -> StartResult {
        guard isProActive else {
            return .requiresPro
        }
        guard host.areActivitiesEnabled else {
            return .disabled
        }
        if !isSubscribed(subscription) {
            subscriptions.append(subscription)
            store.save(subscriptions)
        }
        startSubscriptionPolling()
        await sweepSubscriptions()
        return .started
    }

    func unsubscribe(_ subscription: PipelineSubscription) async {
        subscriptions.removeAll { $0.id == subscription.id }
        store.save(subscriptions)
        for (key, entry) in entries
        where entry.subscriptionID == subscription.id {
            await remove(key, dismissal: .immediate)
        }
        if subscriptions.isEmpty {
            subscriptionTask?.cancel()
            subscriptionTask = nil
        }
    }

    /// Drops subscriptions of accounts that were removed.
    func removeSubscriptions(
        keepingAccounts accountIDs: Set<GitLabAccountID>
    ) async {
        for subscription in subscriptions
        where !accountIDs.contains(subscription.accountID) {
            await unsubscribe(subscription)
        }
    }

    private func startSubscriptionPolling() {
        guard
            subscriptionTask == nil,
            !subscriptions.isEmpty,
            !bindings.isEmpty
        else {
            return
        }
        let interval = subscriptionInterval
        subscriptionTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.sweepSubscriptions()
                try? await Task.sleep(for: interval)
            }
        }
    }

    /// One pass: for each subscription whose account is registered,
    /// follow its newest pipeline. Activities can only be requested
    /// from the foreground, so a background pass does nothing.
    func sweepSubscriptions() async {
        guard
            !isSweeping,
            isProActive(),
            isForeground(),
            host.areActivitiesEnabled
        else {
            return
        }
        isSweeping = true
        defer { isSweeping = false }

        for subscription in subscriptions {
            guard
                let binding = bindings[subscription.accountID],
                let finder = binding.finder,
                let latest = try? await finder.latestPipeline(
                    projectID: subscription.projectID,
                    ref: subscription.ref
                ),
                subscription.matches(latest),
                latest.status.isActivelyChanging,
                let route = latest.route,
                isSubscribed(subscription)
            else {
                continue
            }
            let key = Key(
                accountID: subscription.accountID,
                route: route
            )
            // Already followed, by hand or by this subscription.
            if isTracking(key) {
                continue
            }
            let source = binding.makeSource(route)
            var pipeline = latest
            var stages: [GitLabPipelineStage] = []
            if case let .snapshot(fetched, fetchedStages) =
                await source.fetch()
            {
                pipeline = fetched
                stages = fetchedStages
            }
            // One activity per subscription: the new pipeline
            // replaces the previous one.
            for (otherKey, entry) in entries
            where entry.subscriptionID == subscription.id
                && otherKey != key
            {
                await remove(otherKey, dismissal: .immediate)
            }
            _ = await start(
                key,
                pipeline: pipeline,
                stages: stages,
                isProActive: true,
                subscriptionID: subscription.id,
                relayDescriptor: binding.makeRelayDescriptor(route)
            ) { source }
        }
    }

    // MARK: - Updates

    private func apply(
        _ key: Key,
        pipeline: GitLabPipeline,
        stages: [GitLabPipelineStage]
    ) async {
        guard let entry = entries[key], entry.phase == .tracking else {
            return
        }
        let state = PipelineActivityStateMapper.contentState(
            pipeline: pipeline,
            stages: stages,
            now: now()
        )
        if pipeline.status.isActivelyChanging {
            await host.update(
                id: entry.activityID,
                state: state,
                staleDate: staleDate()
            )
        } else {
            entries[key]?.phase = .finished
            entries[key]?.task?.cancel()
            entries[key]?.task = nil
            relayCoordinator.stop(activityID: entry.activityID)
            await host.end(
                id: entry.activityID,
                state: state,
                dismissal: .after(Self.finishedLinger)
            )
        }
    }

    private func restart(
        _ key: Key,
        entry: Entry,
        pipeline: GitLabPipeline,
        stages: [GitLabPipelineStage]
    ) async {
        await host.end(
            id: entry.activityID,
            state: nil,
            dismissal: .immediate
        )
        relayCoordinator.stop(activityID: entry.activityID)
        entries[key] = nil
        _ = await start(
            key,
            pipeline: pipeline,
            stages: stages,
            isProActive: true,
            subscriptionID: entry.subscriptionID,
            relayDescriptor: entry.relayDescriptor,
            makeSource: entry.makeSource
        )
    }

    // MARK: - Polling

    private func startPolling(_ key: Key) {
        let interval = pollInterval
        entries[key]?.task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard
                    !Task.isCancelled,
                    let self,
                    self.isTracking(key)
                else {
                    return
                }
                await self.pollOnce(key)
            }
        }
    }

    private func pollOnce(_ key: Key) async {
        guard
            let entry = entries[key],
            entry.phase == .tracking,
            !entry.isPolling
        else {
            return
        }
        entries[key]?.isPolling = true
        let result = await entry.source.fetch()
        // The entry may have been stopped or replaced meanwhile.
        guard entries[key]?.activityID == entry.activityID else {
            return
        }
        entries[key]?.isPolling = false
        switch result {
        case let .snapshot(pipeline, stages):
            await apply(key, pipeline: pipeline, stages: stages)
        case .authenticationFailed:
            await remove(key, dismissal: .immediate)
        case .failed:
            break
        }
    }

    // MARK: - Housekeeping

    private func makeRoom() async {
        while entries.count >= Self.maxConcurrent {
            let victim =
                entries
                .filter { $0.value.phase == .finished }
                .min { $0.value.order < $1.value.order }
                ?? entries.min { $0.value.order < $1.value.order }
            guard let victim else {
                return
            }
            await remove(victim.key, dismissal: .immediate)
        }
    }

    private func remove(
        _ key: Key,
        dismissal: PipelineActivityDismissal
    ) async {
        guard let entry = entries.removeValue(forKey: key) else {
            return
        }
        entry.task?.cancel()
        relayCoordinator.stop(activityID: entry.activityID)
        await host.end(
            id: entry.activityID,
            state: nil,
            dismissal: dismissal
        )
    }

    private func staleDate() -> Date {
        now().addingTimeInterval(staleAfter)
    }
}

/// Live ActivityKit implementation.
@MainActor
struct ActivityKitPipelineActivityHost: PipelineActivityHosting {
    var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func request(
        attributes: PipelineActivityAttributes,
        state: PipelineActivityAttributes.ContentState,
        staleDate: Date?,
        wantsPushToken: Bool
    ) throws -> PipelineActivityHandle? {
        let activity = try Activity.request(
            attributes: attributes,
            content: ActivityContent(
                state: state,
                staleDate: staleDate
            ),
            pushType: wantsPushToken ? .token : nil
        )
        return Self.handle(for: activity)
    }

    private static func handle(
        for activity: Activity<PipelineActivityAttributes>?
    ) -> PipelineActivityHandle? {
        guard let activity else {
            return nil
        }
        return PipelineActivityHandle(
            id: activity.id,
            attributes: activity.attributes,
            pushTokens: AsyncStream { continuation in
                let task = Task {
                    for await token in activity.pushTokenUpdates {
                        continuation.yield(token)
                    }
                    continuation.finish()
                }
                continuation.onTermination = { _ in
                    task.cancel()
                }
            }
        )
    }

    nonisolated func update(
        id: String,
        state: PipelineActivityAttributes.ContentState,
        staleDate: Date?
    ) async {
        await activity(id)?.update(
            ActivityContent(state: state, staleDate: staleDate)
        )
    }

    nonisolated func end(
        id: String,
        state: PipelineActivityAttributes.ContentState?,
        dismissal: PipelineActivityDismissal
    ) async {
        await activity(id)?.end(
            state.map { ActivityContent(state: $0, staleDate: nil) },
            dismissalPolicy: dismissal.policy
        )
    }

    nonisolated func endAll() async {
        for activity in Activity<PipelineActivityAttributes>
            .activities
        {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private nonisolated func activity(
        _ id: String
    ) -> Activity<PipelineActivityAttributes>? {
        Activity<PipelineActivityAttributes>.activities.first {
            $0.id == id
        }
    }
}

private extension PipelineActivityDismissal {
    var policy: ActivityUIDismissalPolicy {
        switch self {
        case .immediate:
            .immediate
        case let .after(interval):
            .after(Date().addingTimeInterval(interval))
        }
    }
}

/// Polls with a private detail model, so jobs, trigger jobs and stage
/// projection behave exactly like the detail screen.
@MainActor
final class PipelineDetailActivitySource: PipelineActivitySource {
    private let model: GitLabPipelineDetailModel
    private var didLoad = false

    init(
        accountID: GitLabAccountID,
        route: GitLabPipelineRoute,
        loader: any GitLabPipelineLoading
    ) {
        model = GitLabPipelineDetailModel(
            accountID: accountID,
            route: route,
            cacheLifetime: .active,
            loader: loader,
            isAccountCurrent: { true }
        )
    }

    func fetch() async -> PipelineActivityFetchResult {
        if didLoad {
            await model.refresh()
        } else {
            await model.loadIfNeeded()
            didLoad = true
        }
        if model.authenticationFailure != nil {
            return .authenticationFailed
        }
        guard let pipeline = model.pipeline else {
            return .failed
        }
        return .snapshot(pipeline, model.stages)
    }
}
