import Testing
@testable import GitMobile

@Suite("Pro account limit")
struct ProAccountLimitTests {
    private let limit = ProAccountLimit(freeLimitPerProvider: 1)

    @Test("Free users can add the first account of a provider")
    func firstAccount() {
        #expect(
            limit.canAddAccount(
                providerID: "gitlab",
                existingProviderIDs: [],
                isPro: false
            )
        )
    }

    @Test("Free users are blocked at the per-provider limit")
    func blockedAtLimit() {
        #expect(
            !limit.canAddAccount(
                providerID: "gitlab",
                existingProviderIDs: ["gitlab"],
                isPro: false
            )
        )
    }

    @Test("Accounts of another provider do not count")
    func otherProviderDoesNotCount() {
        #expect(
            limit.canAddAccount(
                providerID: "github",
                existingProviderIDs: ["gitlab"],
                isPro: false
            )
        )
    }

    @Test("Pro lifts the limit")
    func proLiftsLimit() {
        #expect(
            limit.canAddAccount(
                providerID: "gitlab",
                existingProviderIDs: ["gitlab", "gitlab"],
                isPro: true
            )
        )
    }
}
