import Foundation

#if canImport(WidgetKit)
    import WidgetKit
#endif

/// App-side writer of the per-account snapshots that extensions read.
///
/// Sources (Home, Todos, background fetch) each know only part of the
/// picture, so `update` merges into the stored snapshot instead of
/// replacing it. Writing is best effort: a snapshot is derived data and
/// a failed write must never affect the app.
@MainActor
final class SharedSnapshotWriter {
    private let store: SnapshotStore?
    private let now: () -> Date

    /// `store` is `nil` when no App Group container is available; every
    /// operation is then a no-op.
    init(
        store: SnapshotStore?,
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.now = now
    }

    func update(
        accountID: String,
        _ mutate: (inout SharedSnapshot) -> Void
    ) {
        guard let store else {
            return
        }

        var snapshot =
            store.load(accountID: accountID)
            ?? SharedSnapshot(
                accountID: accountID,
                generatedAt: now()
            )
        mutate(&snapshot)
        snapshot.generatedAt = now()

        guard (try? store.save(snapshot)) != nil else {
            return
        }
        reloadWidgets()
    }

    func remove(accountID: String) {
        store?.remove(accountID: accountID)
        reloadWidgets()
    }

    /// Drops snapshots of accounts that no longer exist.
    func removeAll(keeping accountIDs: Set<String>) {
        store?.removeAll(keeping: accountIDs)
        reloadWidgets()
    }

    private func reloadWidgets() {
        #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
