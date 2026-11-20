import Foundation
import Observation
import StoreKit

/// StoreKit 2 entitlement reader. Maps a current subscription for the
/// configured product to the paid tier; anything else is free. The
/// product identifier comes from the build (env override first, like
/// the OAuth client IDs) so dev builds without App Store Connect
/// setup stay free without code changes.
@MainActor
@Observable
final class LocalEntitlementProvider: EntitlementProviding {
    /// nil product ID = the build is not configured for purchases;
    /// every feature stays free and the paywall never appears.
    nonisolated static func configuredProductID(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        informationPropertyList: [String: Any]? = Bundle.main.infoDictionary
    ) -> String? {
        normalizedProductID(environment[environmentKey])
            ?? normalizedProductID(
                informationPropertyList?[informationPropertyListKey] as? String
            )
    }

    private nonisolated static let environmentKey =
        "SUBSCRIPTION_PRODUCT_ID"
    private nonisolated static let informationPropertyListKey =
        "SubscriptionProductID"

    nonisolated var tier: AppFeatureTier {
        MainActor.assumeIsolated { subscriptionTier }
    }

    @ObservationIgnored
    private var subscriptionTier: AppFeatureTier = .free

    private let productID: String?

    init(productID: String?) {
        self.productID = productID
    }

    /// Re-reads the transaction list. Call when the app becomes
    /// active and after purchases or restores — StoreKit 2 has no
    /// push-backed update on iOS without a `Transaction.updates` task,
    /// which the purchase flow owns.
    func refresh() async {
        guard let productID else {
            return
        }

        var tier: AppFeatureTier = .free
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement,
               transaction.productID == productID
            {
                tier = .pro
                break
            }
        }
        subscriptionTier = tier
    }
}

/// Fixed-tier provider for previews, fixtures and paywall styling;
/// not for production use.
@MainActor
@Observable
final class StaticEntitlementProvider {
    let tier: AppFeatureTier

    init(tier: AppFeatureTier) {
        self.tier = tier
    }
}

private nonisolated func normalizedProductID(_ value: String?) -> String? {
    let normalizedValue = value?.trimmingCharacters(
        in: .whitespacesAndNewlines
    )
    guard
        let normalizedValue,
        !normalizedValue.isEmpty,
        !normalizedValue.contains("$(")
    else {
        return nil
    }
    return normalizedValue
}
