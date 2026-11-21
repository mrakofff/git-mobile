import WidgetKit

/// Publishes the Pro flag to the App Group and reloads widgets and
/// controls when it flips, so the placeholder and the data swap without
/// waiting for the next scheduled timeline.
nonisolated struct WidgetReloadingProSink:
    ProEntitlementSink,
    Sendable
{
    let store: AppGroupProEntitlementStore

    func setProActive(_ isActive: Bool) {
        let didChange = store.isProActive != isActive
        store.setProActive(isActive)
        if didChange {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
