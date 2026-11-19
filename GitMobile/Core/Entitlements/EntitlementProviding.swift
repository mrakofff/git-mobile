import Foundation
import SwiftUI

/// The subscription tier the signed experience runs on. Features the
/// user pays for gate through `PremiumGate` on this value.
nonisolated enum AppFeatureTier: String, Sendable {
    case free
    case pro

    /// Whether a gated feature is unlocked at this tier.
    func unlocks(_ requirement: AppFeatureRequirement) -> Bool {
        switch requirement {
        case .free, .pro:
            true
        }
    }
}

/// What tier a gated feature needs. Distinct from `AppFeatureTier`
/// so a feature can demand "any signed-in user" (`free`) or the paid
/// tier (`pro`) without the call sites spelling out comparisons.
nonisolated enum AppFeatureRequirement: String, Sendable {
    case free
    case pro
}

/// Resolves the current subscription entitlement. Only reads what
/// the platform reports — the app never talks to a server about it,
/// which is what keeps the "no data collected" story intact.
nonisolated protocol EntitlementProviding: Sendable {
    var tier: AppFeatureTier { get }
}

/// A free fallback so previews and test surfaces without an injected
/// provider simply show unlocked content.
private struct FreeEntitlementProvider: EntitlementProviding {
    var tier: AppFeatureTier { .free }
}

/// Defaults to free so previews and test surfaces without an
/// injected provider simply show unlocked content.
private struct EntitlementProviderEnvironmentKey:
    EnvironmentKey
{
    static let defaultValue: any EntitlementProviding =
        FreeEntitlementProvider()
}

extension EnvironmentValues {
    var entitlementProvider: any EntitlementProviding {
        get {
            self[EntitlementProviderEnvironmentKey.self]
        }
        set {
            self[EntitlementProviderEnvironmentKey.self] =
                newValue
        }
    }
}
