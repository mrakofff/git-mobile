import Foundation
import StoreKit

/// Single source of truth for "is Pro active". Reads StoreKit 2
/// products and entitlements, listens for transaction updates, and
/// publishes the result to a `ProEntitlementSink` for extensions.
/// Transactions are verified locally (JWS); there is no server.
@MainActor
@Observable
final class ProEntitlementStore {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    enum PurchaseState: Equatable {
        case idle
        case purchasing
        case restoring
        /// Waiting for approval (Ask to Buy, SCA).
        case pending
        case failed(String)

        var isBusy: Bool {
            self == .purchasing || self == .restoring
        }
    }

    let configuration: ProConfiguration
    private(set) var products: [ProPlan: Product] = [:]
    private(set) var productsState: LoadState = .idle
    private(set) var accessState: ProAccessState = .none
    /// Whether the user can still get the introductory offer (trial).
    private(set) var isIntroOfferEligible = false
    private(set) var purchaseState: PurchaseState = .idle
    /// `false` until the first entitlement check finished; callers that
    /// gate on `isProActive` at launch should wait for it.
    private(set) var hasLoadedEntitlements = false

    private let sink: (any ProEntitlementSink)?
    private let now: @Sendable () -> Date

    init(
        configuration: ProConfiguration = .load(),
        sink: (any ProEntitlementSink)? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.configuration = configuration
        self.sink = sink
        self.now = now
    }

    /// Pro is on for a real subscription or the personal-build override.
    var isProActive: Bool {
        isOverrideActive || accessState.isEntitled
    }

    var isOverrideActive: Bool {
        configuration.proOverrideForPersonalBuild
    }

    var accountLimit: ProAccountLimit {
        ProAccountLimit(configuration: configuration)
    }

    /// Loads products and entitlements, then listens for transaction
    /// updates until cancelled. Run it from an app-lifetime `.task`.
    func run() async {
        async let initial: Void = reload()
        for await update in Transaction.updates {
            if case let .verified(transaction) = update {
                await transaction.finish()
            }
            await refreshEntitlements()
        }
        await initial
    }

    func reload() async {
        // Publish the flag before the (possibly slow) product fetch so
        // widgets do not wait on StoreKit.
        await refreshEntitlements()
        await loadProducts()
        await refreshEntitlements()
    }

    func loadProducts() async {
        productsState = .loading
        do {
            let loaded = try await Product.products(
                for: configuration.productIDs
            )
            var byPlan: [ProPlan: Product] = [:]
            for plan in ProPlan.allCases {
                byPlan[plan] = loaded.first {
                    $0.id == plan.productID(in: configuration)
                }
            }
            products = byPlan
            isIntroOfferEligible =
                await loaded.first?.subscription?
                .isEligibleForIntroOffer ?? false
            productsState = .loaded
        } catch {
            productsState = .failed(error.localizedDescription)
        }
    }

    func purchase(_ plan: ProPlan) async {
        guard
            let product = products[plan],
            !purchaseState.isBusy
        else {
            return
        }
        purchaseState = .purchasing
        do {
            switch try await product.purchase() {
            case let .success(.verified(transaction)):
                await transaction.finish()
                purchaseState = .idle
                await refreshEntitlements()
            case .success(.unverified):
                purchaseState = .failed(
                    "The purchase couldn’t be verified."
                )
            case .pending:
                purchaseState = .pending
            case .userCancelled:
                purchaseState = .idle
            @unknown default:
                purchaseState = .idle
            }
        } catch {
            purchaseState = .failed(error.localizedDescription)
        }
    }

    /// Re-syncs with the App Store (may prompt for sign-in).
    func restore() async {
        guard !purchaseState.isBusy else { return }
        purchaseState = .restoring
        do {
            try await AppStore.sync()
            purchaseState = .idle
        } catch {
            purchaseState = .failed(error.localizedDescription)
        }
        await refreshEntitlements()
    }

    func refreshEntitlements() async {
        var snapshots: [ProSubscriptionSnapshot] = []
        for await result in Transaction.currentEntitlements {
            if case let .verified(transaction) = result {
                snapshots.append(
                    ProSubscriptionSnapshot(
                        productID: transaction.productID,
                        status: .subscribed,
                        expirationDate: transaction.expirationDate,
                        revocationDate: transaction.revocationDate
                    )
                )
            }
        }
        // Group statuses add grace/retry/expired detail that
        // `currentEntitlements` omits.
        if
            let subscription =
                products.values.first?.subscription,
            let statuses = try? await subscription.status
        {
            for status in statuses {
                guard
                    case let .verified(transaction) =
                        status.transaction
                else {
                    continue
                }
                snapshots.append(
                    ProSubscriptionSnapshot(
                        productID: transaction.productID,
                        status: Self.subscriptionStatus(
                            for: status.state
                        ),
                        expirationDate: transaction.expirationDate,
                        revocationDate: transaction.revocationDate
                    )
                )
            }
        }
        accessState = ProAccessState.evaluate(
            snapshots: snapshots,
            productIDs: configuration.productIDs,
            now: now()
        )
        hasLoadedEntitlements = true
        sink?.setProActive(isProActive)
    }

    private static func subscriptionStatus(
        for state: Product.SubscriptionInfo.RenewalState
    ) -> ProSubscriptionStatus {
        switch state {
        case .subscribed: .subscribed
        case .inGracePeriod: .inGracePeriod
        case .inBillingRetryPeriod: .inBillingRetryPeriod
        case .revoked: .revoked
        default: .expired
        }
    }
}
