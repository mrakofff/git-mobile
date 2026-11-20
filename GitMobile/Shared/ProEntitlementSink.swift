import Foundation

/// Where the app publishes "Pro is active" so extensions can gate
/// themselves without StoreKit.
nonisolated protocol ProEntitlementSink: Sendable {
    func setProActive(_ isActive: Bool)
}

/// Pro flag in the App Group's `UserDefaults`.
nonisolated struct AppGroupProEntitlementStore:
    ProEntitlementSink,
    Sendable
{
    static let proActiveKey = "pro.isActive"

    /// `UserDefaults` is thread-safe but not annotated `Sendable`.
    private nonisolated(unsafe) let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// `nil` when the App Group defaults cannot be opened.
    static func appGroup(
        identifier: String = SharedAppGroup.identifier
    ) -> AppGroupProEntitlementStore? {
        UserDefaults(suiteName: identifier).map {
            AppGroupProEntitlementStore(defaults: $0)
        }
    }

    var isProActive: Bool {
        defaults.bool(forKey: Self.proActiveKey)
    }

    func setProActive(_ isActive: Bool) {
        defaults.set(isActive, forKey: Self.proActiveKey)
    }
}
