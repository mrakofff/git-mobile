import Foundation
import StoreKitTest
import Testing
@testable import GitMobile

private final class SinkSpy: ProEntitlementSink, @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool?
    var last: Bool? {
        lock.withLock { value }
    }
    func setProActive(_ isActive: Bool) {
        lock.withLock { value = isActive }
    }
}

/// Runs the real store against the local `GitMobile.storekit` config:
/// purchase -> Pro on, expiry -> Pro off, without restarting the store.
///
/// `xcodebuild test` on Xcode 26+ cannot push the scheme's `.storekit`
/// config to the simulator's storekitd (`SKInternalErrorDomain 3`):
/// products never load. Fixture-based `ProAccessStateTests` cover the
/// CLI; run this suite from the Xcode IDE for the full round-trip.
struct ProEntitlementStoreStoreKitTests {
    private static let configURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "Configuration/GitMobile.storekit")

    private func waitUntil(
        _ condition: () -> Bool
    ) async -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return condition()
    }

    @Test("Purchase activates Pro and expiry removes it via Transaction.updates")
    func purchaseThenExpire() async throws {
        let session = try SKTestSession(contentsOf: Self.configURL)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()

        var configuration = ProConfiguration.fallback
        configuration.proOverrideForPersonalBuild = false
        let spy = SinkSpy()
        let store = ProEntitlementStore(
            configuration: configuration,
            sink: spy
        )
        let listener = Task { await store.run() }
        defer { listener.cancel() }

        _ = await waitUntil { store.productsState != .loading }
        if store.productsState != .loaded {
            // Xcode 26+ CLI cannot sync the scheme's `.storekit` config
            // to the simulator's storekitd, so products never load; the
            // purchase/expiry round-trip must run from the Xcode IDE.
            withKnownIssue {
                Issue.record(
                    "StoreKit config not synced (SKInternalErrorDomain 3)"
                )
            }
            return
        }
        #expect(store.productsState == .loaded)
        #expect(store.products[.month]?.displayPrice == "$2.99")
        #expect(store.isIntroOfferEligible)
        #expect(!store.isProActive)

        try await session.buyProduct(productIdentifier: "pro.monthly")
        #expect(await waitUntil { store.isProActive })
        #expect(spy.last == true)

        try session.expireSubscription(productIdentifier: "pro.monthly")
        #expect(await waitUntil { !store.isProActive })
        #expect(spy.last == false)
        #expect(store.accessState == .expired)
    }
}
