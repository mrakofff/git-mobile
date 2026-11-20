import Foundation
import Testing
@testable import GitMobile

@Suite("Pro access state")
struct ProAccessStateTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private let ids: Set<String> = ["pro.monthly", "pro.yearly"]
    private var future: Date { now.addingTimeInterval(86_400) }
    private var past: Date { now.addingTimeInterval(-86_400) }

    private func snapshot(
        _ status: ProSubscriptionStatus,
        expires: Date? = nil,
        revoked: Date? = nil,
        product productID: String = "pro.monthly"
    ) -> ProSubscriptionSnapshot {
        ProSubscriptionSnapshot(
            productID: productID,
            status: status,
            expirationDate: expires,
            revocationDate: revoked
        )
    }

    private func evaluate(
        _ snapshots: [ProSubscriptionSnapshot]
    ) -> ProAccessState {
        ProAccessState.evaluate(
            snapshots: snapshots,
            productIDs: ids,
            now: now
        )
    }

    @Test("No subscriptions means no access")
    func none() {
        #expect(evaluate([]) == .none)
        #expect(!evaluate([]).isEntitled)
    }

    @Test("Subscribed with a future expiry is active")
    func active() {
        let state = evaluate([
            snapshot(.subscribed, expires: future)
        ])
        #expect(state == .active(expiresAt: future))
        #expect(state.isEntitled)
    }

    @Test("Subscribed but past its expiry is expired")
    func expiredByDate() {
        let state = evaluate([
            snapshot(.subscribed, expires: past)
        ])
        #expect(state == .expired)
        #expect(!state.isEntitled)
    }

    @Test("Expired and billing-retry states are not entitled")
    func expiredStates() {
        #expect(evaluate([snapshot(.expired, expires: past)]) == .expired)
        #expect(
            evaluate([snapshot(.inBillingRetryPeriod, expires: past)])
                == .expired
        )
    }

    @Test("Grace period keeps access")
    func grace() {
        let state = evaluate([
            snapshot(.inGracePeriod, expires: past)
        ])
        #expect(state == .gracePeriod(expiresAt: past))
        #expect(state.isEntitled)
    }

    @Test("Revoked status or revocation date removes access")
    func revoked() {
        #expect(evaluate([snapshot(.revoked)]) == .revoked)
        #expect(
            evaluate([
                snapshot(.subscribed, expires: future, revoked: past)
            ]) == .revoked
        )
    }

    @Test("A grace snapshot beats the stale entitlement for the same plan")
    func graceBeatsStaleEntitlement() {
        let state = evaluate([
            snapshot(.subscribed, expires: past),
            snapshot(.inGracePeriod, expires: past),
        ])
        #expect(state.isEntitled)
    }

    @Test("Any active plan wins over expired or revoked ones")
    func bestWins() {
        let state = evaluate([
            snapshot(.revoked, product: "pro.monthly"),
            snapshot(.subscribed, expires: future, product: "pro.yearly"),
        ])
        #expect(state == .active(expiresAt: future))
    }

    @Test("Unrelated products are ignored")
    func ignoresOtherProducts() {
        let state = evaluate([
            snapshot(.subscribed, expires: future, product: "other.product")
        ])
        #expect(state == .none)
    }
}
