import Foundation

/// Billing plans offered by Pro.
nonisolated enum ProPlan: String, CaseIterable, Sendable {
    case month
    case year

    func productID(in configuration: ProConfiguration) -> String {
        switch self {
        case .month: configuration.monthlyProductID
        case .year: configuration.yearlyProductID
        }
    }
}

/// Where a subscription stands, independent of StoreKit types so the
/// decision logic can be tested on fixtures.
nonisolated enum ProSubscriptionStatus: Equatable, Sendable {
    case subscribed
    case inGracePeriod
    case inBillingRetryPeriod
    case expired
    case revoked
}

/// One subscription as reported by StoreKit, reduced to what the
/// access decision needs.
nonisolated struct ProSubscriptionSnapshot: Equatable, Sendable {
    var productID: String
    var status: ProSubscriptionStatus
    var expirationDate: Date?
    var revocationDate: Date?
}

/// Result of evaluating the user's subscriptions.
nonisolated enum ProAccessState: Equatable, Sendable {
    case none
    case active(expiresAt: Date?)
    /// Payment failed but Apple still grants access while it retries.
    case gracePeriod(expiresAt: Date?)
    case expired
    case revoked

    var isEntitled: Bool {
        switch self {
        case .active, .gracePeriod: true
        case .none, .expired, .revoked: false
        }
    }

    /// Picks the best state across all Pro products: entitled beats
    /// not entitled, `active` beats `gracePeriod`, then `revoked`
    /// beats `expired` beats `none`. Snapshots for other products are
    /// ignored.
    static func evaluate(
        snapshots: [ProSubscriptionSnapshot],
        productIDs: Set<String>,
        now: Date
    ) -> ProAccessState {
        snapshots
            .filter { productIDs.contains($0.productID) }
            .map { state(for: $0, now: now) }
            .max { $0.rank < $1.rank }
            ?? .none
    }

    private static func state(
        for snapshot: ProSubscriptionSnapshot,
        now: Date
    ) -> ProAccessState {
        if
            snapshot.revocationDate != nil
                || snapshot.status == .revoked
        {
            return .revoked
        }
        switch snapshot.status {
        case .subscribed:
            if
                let expiry = snapshot.expirationDate,
                expiry <= now
            {
                return .expired
            }
            return .active(expiresAt: snapshot.expirationDate)
        case .inGracePeriod:
            return .gracePeriod(
                expiresAt: snapshot.expirationDate
            )
        case .inBillingRetryPeriod, .expired:
            return .expired
        case .revoked:
            return .revoked
        }
    }

    private var rank: Int {
        switch self {
        case .none: 0
        case .expired: 1
        case .revoked: 2
        case .gracePeriod: 3
        case .active: 4
        }
    }
}
