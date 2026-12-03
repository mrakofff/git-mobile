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

/// Follows the push-token lifecycle for tracked pipelines and mirrors
/// each registration into the relay: activities are started with
/// `pushType: .token`, token updates re-register, and tokens are
/// unregistered when tracking stops. With the relay's `hookURL` the
/// project's webhook is ensured on the Git host (and removed with the
/// last tracked pipeline). All failures are silent — the local polling
/// path keeps working without the relay.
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

    private var records: [String: Record] = [:]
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

    private static func short(_ activityID: String) -> String {
        String(activityID.prefix(8))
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
