import Foundation

/// Lets a provider describe a tracked pipeline to the relay. The
/// target is resolved lazily (and may be `nil`) because some providers
/// need a lookup first (GitHub resolves owner/name from the numeric
/// repository id). `webhooks` creates and removes the Git host hook the
/// relay is fed by; `nil` keeps the pipeline relay-registered only.
nonisolated struct PipelineActivityRelayDescriptor: Sendable {
    var makeTarget:
        @Sendable () async -> RelayLiveActivityRegistration.Target?
    var webhooks: (any PipelineWebhookManaging)?
}

/// Describes one subscription to the relay: the project identifiers the
/// webhook is matched against (resolved lazily — GitHub needs the
/// owner/name lookup), and the webhook service keeping the project's
/// hook in place for as long as the subscription lives.
nonisolated struct PipelineProjectRelayDescriptor: Sendable {
    var makeSubscription:
        @Sendable () async -> RelayPushToStartSubscription?
    var webhooks: (any PipelineWebhookManaging)?

    /// Pipeline tracking uses the same descriptor for both purposes:
    /// a project descriptor and a pipeline descriptor are built the
    /// same way per provider.
    static func makeSubscription(
        pipeline target: RelayLiveActivityRegistration.Target,
        ref: String?
    ) -> RelayPushToStartSubscription? {
        switch target {
        case let .gitlab(projectID, _):
            .init(target: .gitlab(projectID: projectID), ref: ref)
        case let .github(owner, repo, _):
            .init(target: .github(owner: owner, repo: repo), ref: ref)
        case .bitbucket:
            nil
        }
    }
}

/// Follows the push-token lifecycle for tracked pipelines and mirrors
/// each registration into the relay: activities are started with
/// `pushType: .token`, token updates re-register, and tokens are
/// unregistered when tracking stops. With the relay's `hookURL` the
/// project's webhook is ensured on the Git host (and removed with the
/// last tracked pipeline). All failures are silent — the local polling
/// path keeps working without the relay.
///
/// Besides live activities the coordinator also mirrors the standing
/// subscriptions (push-to-start, iOS 17.2+): the device's push-to-start
/// token and the full subscription list are re-registered on every
/// change, and each subscribed project's webhook is kept in place while
/// any subscription covers it — that is what boots a brand-new card
/// while the app is suspended.
@MainActor
final class PipelineActivityRelayCoordinator {
    private struct Record {
        let attributes: PipelineActivityAttributes
        let descriptor: PipelineActivityRelayDescriptor
        var lastRegisteredToken: String?
        /// Set once the target resolved; `stop` needs it to release
        /// the project's webhook.
        var target: RelayLiveActivityRegistration.Target?
        var observationTask: Task<Void, Never>?
    }

    /// A subscription's lifecycle needs its (possibly lazily resolved)
    /// project target and webhook service.
    private struct SubscriptionRecord {
        let subscription: PipelineSubscription
        let descriptor: PipelineProjectRelayDescriptor
        /// Set once `makeSubscription` resolved.
        var target: RelayPushToStartSubscription.Target?
    }

    private var records: [String: Record] = [:]
    private var subscriptionRecords: [String: SubscriptionRecord] = [:]
    private var lastSyncedRegistrations: [String: RelayPushToStartRegistration] = [:]
    private var pushToStartObservation: Task<Void, Never>?
    private var pushToStartToken: String?
    private var syncTask: Task<Void, Never>?
    private let client: RelayClient?
    private let environment: RelayEnvironment
    private let webhooks: PipelineWebhookRegistry

    init(
        client: RelayClient?,
        environment: RelayEnvironment,
        webhooks: PipelineWebhookRegistry = PipelineWebhookRegistry()
    ) {
        self.client = client
        self.environment = environment
        self.webhooks = webhooks
    }

    /// Whether registrations can be sent at all (a relay base URL is
    /// configured). Decides whether activities start with a push token.
    var isConfigured: Bool {
        client != nil
    }

    /// Starts observing the activity's push-token stream and, once a
    /// token arrives, sends the registration. Called by the tracker
    /// when an entry is created.
    func observe(
        _ activity: PipelineActivityHandle,
        descriptor: PipelineActivityRelayDescriptor
    ) {
        let activityID = activity.id
        RelayLog.log(
            "observe activity=\(Self.short(activityID)) "
                + "client=\(client != nil) "
                + "webhooks=\(descriptor.webhooks != nil)"
        )
        guard client != nil else {
            return
        }
        let tokens = activity.pushTokens
        records[activityID] = Record(
            attributes: activity.attributes,
            descriptor: descriptor,
            lastRegisteredToken: nil,
            target: nil,
            observationTask: Task { [weak self] in
                for await tokenData in tokens {
                    guard let token = Self.tokenHex(tokenData) else {
                        RelayLog.log("push token empty, ignored")
                        continue
                    }
                    RelayLog.log("push token received length=\(token.count)")
                    await self?.register(
                        activityID: activityID,
                        token: token
                    )
                }
            }
        )
    }

    /// Stops tracking: unregister from the relay and drop the token
    /// observation.
    func stop(activityID: String) {
        guard let record = records.removeValue(forKey: activityID) else {
            return
        }
        RelayLog.log(
            "stop activity=\(Self.short(activityID)) "
                + "hasTarget=\(record.target != nil)"
        )
        record.observationTask?.cancel()
        let client = client
        let webhooks = webhooks
        Task {
            await client?.unregister(activityID: activityID)
            if
                let target = record.target,
                let service = record.descriptor.webhooks
            {
                RelayLog.log("untrack \(target.projectIdentifier)")
                await webhooks.untrack(
                    activityID: activityID,
                    target: target,
                    service: service
                )
            }
        }
    }

    // MARK: - Push-to-start (subscriptions)

    /// Starts observing the device's push-to-start token stream and
    /// keeps the relay's registration in sync with `subscriptions`.
    /// `makeService` supplies a fresh webhook service keyed by
    /// subscription, so per-host credentials stay with their session.
    func observePushToStart(
        tokens: AsyncStream<Data>,
        subscriptions: [PipelineSubscription],
        makeDescriptor:
            @MainActor (PipelineSubscription) -> PipelineProjectRelayDescriptor?
    ) {
        guard client != nil else {
            RelayLog.log("push-to-start observe skipped: no relay client")
            return
        }
        for subscription in subscriptions {
            syncSubscriptionRecord(subscription, makeDescriptor)
        }
        subscriptionRecords = subscriptionRecords.filter {
            _, record in subscriptions.contains { $0.id == record.subscription.id }
        }
        startPushToStartObservation(tokens)
        scheduleSync()
    }

    /// One subscription was added or changed.
    func subscribe(
        _ subscription: PipelineSubscription,
        descriptor: PipelineProjectRelayDescriptor?
    ) {
        guard client != nil else {
            return
        }
        if let descriptor {
            syncSubscriptionRecord(subscription) { _ in descriptor }
        }
        scheduleSync()
    }

    /// One subscription went away: its webhook may go too.
    func unsubscribe(_ subscription: PipelineSubscription) async {
        let removed = subscriptionRecords.removeValue(forKey: subscription.id)
        lastSyncedRegistrations.removeValue(forKey: subscription.id)
        scheduleSync()
        if
            let removed,
            let target = removed.target,
            let service = removed.descriptor.webhooks
        {
            // Untracked as a project concern, not per subscription id.
            RelayLog.log("untrack \(Self.projectIdentifier(target))")
            await webhooks.untrack(
                activityID: subscription.id,
                target: Self.activityTarget(target),
                service: service
            )
        }
    }

    /// Tear everything down: no relay, no token observation.
    func stopPushToStart() {
        pushToStartObservation?.cancel()
        pushToStartObservation = nil
        pushToStartToken = nil
        guard client != nil else {
            return
        }
        let client = client
        let webhooks = webhooks
        let targets = subscriptionRecords
        subscriptionRecords = [:]
        lastSyncedRegistrations = [:]
        Task { [webhooks] in
            await client?.removePushToStart()
            for record in targets.values {
                if
                    let target = record.target,
                    let service = record.descriptor.webhooks
                {
                    await webhooks.untrack(
                        activityID: record.subscription.id,
                        target: Self.activityTarget(target),
                        service: service
                    )
                }
            }
        }
    }

    private func syncSubscriptionRecord(
        _ subscription: PipelineSubscription,
        _ makeDescriptor:
            @MainActor (PipelineSubscription) -> PipelineProjectRelayDescriptor?
    ) {
        guard subscriptionRecords[subscription.id] == nil else {
            return
        }
        guard let descriptor = makeDescriptor(subscription) else {
            RelayLog.log(
                "push-to-start subscription \(Self.short(subscription.id)) has no relay recipe"
            )
            return
        }
        subscriptionRecords[subscription.id] = SubscriptionRecord(
            subscription: subscription,
            descriptor: descriptor,
            target: nil
        )
    }

    private func startPushToStartObservation(_ tokens: AsyncStream<Data>) {
        guard pushToStartObservation == nil else {
            return
        }
        pushToStartObservation = Task { [weak self] in
            for await tokenData in tokens {
                guard let token = Self.tokenHex(tokenData) else {
                    RelayLog.log("push-to-start token empty, ignored")
                    continue
                }
                RelayLog.log("push-to-start token received length=\(token.count)")
                guard let self else {
                    return
                }
                self.pushToStartToken = token
                Task { await self.syncPushToStart() }
                // The stream stays alive for further token rotations.
            }
        }
    }

    /// Rebuilds the registration from the current subscriptions and the
    /// latest push-to-start token, keeping the webhook of every project
    /// that is still covered.
    private func syncPushToStart() async {
        guard let client, let token = pushToStartToken else {
            return
        }
        // Resolving the lazy targets happens before any relay call.
        for (id, record) in subscriptionRecords
        where record.target == nil {
            guard
                let subscription = await record.descriptor.makeSubscription()
            else {
                RelayLog.log(
                    "push-to-start subscription \(Self.short(id)) target unresolved"
                )
                continue
            }
            subscriptionRecords[id]?.target = subscription.target
        }
        let registrations = subscriptionRecords.values.compactMap {
            record -> RelayPushToStartSubscription? in
            record.target.map { .init(target: $0, ref: record.subscription.ref) }
        }
        guard !registrations.isEmpty else {
            return
        }
        let registration = RelayPushToStartRegistration(
            pushToken: token,
            environment: environment.rawValue,
            subscriptions: registrations
        )
        let key = Self.projectIdentifierString(registration)
        if lastSyncedRegistrations[key] == registration {
            RelayLog.log("push-to-start sync skipped: nothing changed")
            return
        }
        lastSyncedRegistrations[key] = registration
        switch await client.registerPushToStartReportingFailure(registration) {
        case let .success(hookURL):
            RelayLog.log("relay push-to-start register ok env=\(environment.rawValue) subscriptions=\(registrations.count)")
            // Every covered project needs its webhook while subscribed.
            await ensureSubscriptionHooks(hookURL: hookURL)
        case let .failure(failure):
            RelayLog.log("relay push-to-start register failed: \(failure)")
        }
    }

    private func ensureSubscriptionHooks(hookURL: URL) async {
        let webhooks = webhooks
        for (id, record) in subscriptionRecords {
            guard
                let target = record.target,
                let service = record.descriptor.webhooks
            else {
                continue
            }
            RelayLog.log("webhook track subscription \(Self.short(id)) \(Self.projectIdentifier(record.target))")
            await webhooks.track(
                activityID: id,
                target: Self.activityTarget(target),
                service: service,
                hookURL: hookURL
            )
        }
    }

    private func scheduleSync() {
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            // Debounce bursts of subscription changes.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else {
                return
            }
            await self?.syncPushToStart()
        }
    }

    private static func short(_ id: String) -> String {
        String(id.prefix(8))
    }

    /// Registration identity: the same content under different
    /// environment/subscription states must not be deduplicated.
    private static func projectIdentifierString(
        _ registration: RelayPushToStartRegistration
    ) -> String {
        "env=\(registration.environment)"
    }

    private static func activityTarget(
        _ target: RelayPushToStartSubscription.Target
    ) -> RelayLiveActivityRegistration.Target {
        switch target {
        case let .gitlab(projectID):
            .gitlab(projectID: projectID, pipelineID: 1)
        case let .github(owner, repo):
            .github(owner: owner, repo: repo, runID: 1)
        }
    }

    private static func projectIdentifier(
        _ target: RelayPushToStartSubscription.Target?
    ) -> String {
        switch target {
        case let .gitlab(projectID): "gitlab:\(projectID)"
        case let .github(owner, repo): "github:\(owner)/\(repo)".lowercased()
        case nil: "unresolved"
        }
    }

    private func register(
        activityID: String,
        token: String
    ) async {
        guard
            let client,
            let record = records[activityID],
            record.lastRegisteredToken != token
        else {
            RelayLog.log("register skipped: unknown activity or token already sent")
            return
        }
        guard let target = await record.descriptor.makeTarget() else {
            RelayLog.log("makeTarget returned nil, nothing registered")
            return
        }
        RelayLog.log(
            "target resolved \(target.provider) \(target.projectIdentifier)"
        )
        // Tracking may have stopped while the target was resolved;
        // registering now would leave a row nobody unregisters.
        guard records[activityID] != nil else {
            RelayLog.log("stopped while target resolved, not registering")
            return
        }
        records[activityID]?.lastRegisteredToken = token
        records[activityID]?.target = target
        let registration = await client.registerReportingFailure(
            RelayLiveActivityRegistration(
                activityID: activityID,
                pushToken: token,
                environment: environment.rawValue,
                target: target,
                attributes: RelayActivityAttributes(record.attributes)
            )
        )
        let hookURL: URL?
        switch registration {
        case let .success(url):
            hookURL = url
            RelayLog.log(
                "relay register ok env=\(environment.rawValue) hookURL=yes"
            )
        case let .failure(failure):
            hookURL = nil
            RelayLog.log(
                "relay register failed: \(failure) hookURL=no"
            )
        }
        guard
            let hookURL,
            let service = record.descriptor.webhooks,
            records[activityID] != nil
        else {
            if hookURL != nil {
                RelayLog.log("no webhook step: provider has none or stopped")
            }
            // FALLBACK POINT (silent-push stage, not built yet): the
            // relay did not accept the registration or the provider has
            // no webhook support, so nothing delivers events while the
            // app is suspended. The local polling path keeps the
            // activity updating while the app runs.
            return
        }
        let hooked = await webhooks.track(
            activityID: activityID,
            target: target,
            service: service,
            hookURL: hookURL
        )
        RelayLog.log("webhook \(hooked ? "in place" : "NOT in place")")
        if !hooked {
            // FALLBACK POINT (silent-push stage, not built yet): the
            // webhook could not be created (no Maintainer/admin rights,
            // host unreachable). Same local-only behaviour for now.
        }
    }

    private static func tokenHex(
        _ data: Data
    ) -> String? {
        let hex = data.map {
            String(format: "%02x", $0)
        }.joined()
        return hex.isEmpty ? nil : hex
    }
}
