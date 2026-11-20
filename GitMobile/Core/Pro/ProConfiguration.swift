import Foundation

/// Pro settings read from the bundled `Pro.plist`, so product IDs, the
/// free-account limit and the personal-build override change without
/// touching code. Trial length is NOT here: it comes from the product's
/// introductory offer (`.storekit` locally, App Store Connect in prod).
nonisolated struct ProConfiguration: Equatable, Sendable {
    /// Launch argument that switches the personal-build override off so
    /// the paywall and gates can be exercised.
    static let overrideOffLaunchArgument = "-pro_override_off"

    var monthlyProductID: String
    var yearlyProductID: String
    /// Free accounts allowed per provider (keyed by provider ID).
    var freeAccountLimitPerProvider: Int
    /// When `true`, Pro counts as active without a subscription.
    var proOverrideForPersonalBuild: Bool

    static let fallback = ProConfiguration(
        monthlyProductID: "pro.monthly",
        yearlyProductID: "pro.yearly",
        freeAccountLimitPerProvider: 1,
        proOverrideForPersonalBuild: false
    )

    /// `nil` when a required key is missing or has the wrong type.
    init?(plist: [String: Any]) {
        guard
            let monthly = plist["ProMonthlyProductID"] as? String,
            let yearly = plist["ProYearlyProductID"] as? String,
            let limit =
                plist["FreeAccountLimitPerProvider"] as? Int,
            let override =
                plist["ProOverrideForPersonalBuild"] as? Bool
        else {
            return nil
        }
        self.init(
            monthlyProductID: monthly,
            yearlyProductID: yearly,
            freeAccountLimitPerProvider: limit,
            proOverrideForPersonalBuild: override
        )
    }

    init(
        monthlyProductID: String,
        yearlyProductID: String,
        freeAccountLimitPerProvider: Int,
        proOverrideForPersonalBuild: Bool
    ) {
        self.monthlyProductID = monthlyProductID
        self.yearlyProductID = yearlyProductID
        self.freeAccountLimitPerProvider =
            freeAccountLimitPerProvider
        self.proOverrideForPersonalBuild =
            proOverrideForPersonalBuild
    }

    /// Loads `Pro.plist` from `bundle`; a missing or malformed file
    /// falls back to a strict config (no override) so a packaging
    /// mistake can never silently grant Pro.
    static func load(
        bundle: Bundle = .main,
        arguments: [String] =
            ProcessInfo.processInfo.arguments
    ) -> ProConfiguration {
        var configuration =
            bundle.url(
                forResource: "Pro",
                withExtension: "plist"
            )
            .flatMap { NSDictionary(contentsOf: $0) }
            .flatMap { $0 as? [String: Any] }
            .flatMap(ProConfiguration.init(plist:))
            ?? .fallback
        if arguments.contains(overrideOffLaunchArgument) {
            configuration.proOverrideForPersonalBuild = false
        }
        return configuration
    }

    var productIDs: Set<String> {
        [monthlyProductID, yearlyProductID]
    }
}
