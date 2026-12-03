import Foundation

/// Provider-neutral management of the webhook that delivers pipeline
/// events to the relay. Implementations talk to the Git host with the
/// session's own credential, on the device — the relay never sees it.
nonisolated protocol PipelineWebhookManaging: Sendable {
    /// Identifies the Git host (API base URL), so two hosts with the
    /// same project id never share a hook record.
    var scope: String { get }

    /// Idempotent: returns the id of the existing hook that delivers to
    /// `hookURL`, creating one (pipeline events only, `secret` as the
    /// shared secret) when none exists.
    func ensureHook(
        for target: RelayLiveActivityRegistration.Target,
        hookURL: URL,
        secret: String
    ) async throws -> String

    func removeHook(
        for target: RelayLiveActivityRegistration.Target,
        hookID: String
    ) async throws
}

nonisolated enum PipelineWebhookError: Error, Equatable {
    case unsupportedTarget
}

/// Which hooks this app created, and who still needs them. A hook is
/// created when the first tracked pipeline of a project registers and
/// removed when the last one stops — only hooks the app created (found
/// by the exact relay `hookURL`) are ever touched. Every failure
/// (403/404 without admin rights, unreachable host) is swallowed: the
/// activity keeps updating locally.
///
/// Trackers are in memory only (tracking does not survive a relaunch);
/// the `project → hookID` map is persisted, so a hook left behind by a
/// killed app is reused and later removed instead of leaking.
@MainActor
final class PipelineWebhookRegistry {
    struct HookRecord: Codable, Equatable {
        var hookID: String
        var hookURL: String
    }

    private let defaults: UserDefaults
    private let storageKey: String
    private var hooks: [String: HookRecord]
    /// Activity ids that currently rely on each project's hook.
    private var trackers: [String: Set<String>] = [:]
    private var pending: [String: Task<String?, Never>] = [:]

    init(
        defaults: UserDefaults = .standard,
        storageKey: String = "pipelineWebhookRegistry.v1"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
        hooks =
            defaults.data(forKey: storageKey).flatMap {
                try? JSONDecoder().decode(
                    [String: HookRecord].self,
                    from: $0
                )
            } ?? [:]
    }

    /// Makes sure the project of `target` delivers to `hookURL` while
    /// `activityID` is tracked. `true` when the hook is in place.
    @discardableResult
    func track(
        activityID: String,
        target: RelayLiveActivityRegistration.Target,
        service: any PipelineWebhookManaging,
        hookURL: URL
    ) async -> Bool {
        let key = Self.key(service, target)
        RelayLog.log("webhook track \(target.projectIdentifier)")
        let isFirst = trackers[key, default: []].isEmpty
        trackers[key, default: []].insert(activityID)
        // Later trackers of a verified project only join.
        if !isFirst, hooks[key]?.hookURL == hookURL.absoluteString {
            return true
        }

        let owner = pending[key] == nil
        let task =
            pending[key]
            ?? Task { [self] in
                await createOrFind(
                    key: key,
                    target: target,
                    service: service,
                    hookURL: hookURL
                )
            }
        pending[key] = task
        let hookID = await task.value
        if owner {
            pending[key] = nil
        }
        guard let hookID else {
            return false
        }
        guard trackers[key]?.isEmpty == false else {
            // Everything stopped while the hook was being created.
            if owner {
                hooks[key] = nil
                persist()
                await remove(hookID: hookID, target: target, service: service)
            }
            return false
        }
        return true
    }

    /// `activityID` no longer needs the hook; the last tracker of a
    /// project removes it.
    func untrack(
        activityID: String,
        target: RelayLiveActivityRegistration.Target,
        service: any PipelineWebhookManaging
    ) async {
        let key = Self.key(service, target)
        guard trackers[key]?.remove(activityID) != nil else {
            return
        }
        guard trackers[key]?.isEmpty == true else {
            return
        }
        trackers[key] = nil
        // No record yet means the hook is still being created; its
        // creator removes it once it sees nobody left.
        guard let record = hooks.removeValue(forKey: key) else {
            return
        }
        persist()
        await remove(hookID: record.hookID, target: target, service: service)
    }

    private func remove(
        hookID: String,
        target: RelayLiveActivityRegistration.Target,
        service: any PipelineWebhookManaging
    ) async {
        do {
            try await service.removeHook(for: target, hookID: hookID)
            RelayLog.log("webhook removed \(target.projectIdentifier) hook=\(hookID)")
        } catch {
            RelayLog.log(
                "webhook remove failed \(target.projectIdentifier): "
                    + RelayLog.describe(error)
            )
        }
    }

    private func createOrFind(
        key: String,
        target: RelayLiveActivityRegistration.Target,
        service: any PipelineWebhookManaging,
        hookURL: URL
    ) async -> String? {
        // A hook recorded for another relay URL (install identity was
        // reset) is ours too, but dead: drop it before creating anew.
        if let old = hooks[key], old.hookURL != hookURL.absoluteString {
            hooks[key] = nil
            await remove(hookID: old.hookID, target: target, service: service)
        }
        let hookID: String
        do {
            hookID = try await service.ensureHook(
                for: target,
                hookURL: hookURL,
                secret: hookURL.lastPathComponent
            )
        } catch {
            RelayLog.log(
                "webhook ensure failed \(target.projectIdentifier): "
                    + RelayLog.describe(error)
            )
            return nil
        }
        hooks[key] = HookRecord(
            hookID: hookID,
            hookURL: hookURL.absoluteString
        )
        persist()
        return hookID
    }

    private func persist() {
        defaults.set(
            try? JSONEncoder().encode(hooks),
            forKey: storageKey
        )
    }

    private static func key(
        _ service: any PipelineWebhookManaging,
        _ target: RelayLiveActivityRegistration.Target
    ) -> String {
        "\(service.scope)|\(target.projectIdentifier)"
    }
}
