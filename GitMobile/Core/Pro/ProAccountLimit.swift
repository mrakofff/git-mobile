import Foundation

/// Free accounts are limited per provider; Pro lifts the limit.
nonisolated struct ProAccountLimit: Equatable, Sendable {
    /// Provider key used until the session model carries a real
    /// provider ID: every existing account is a GitLab account.
    static let gitlabProviderID = "gitlab"

    var freeLimitPerProvider: Int

    init(configuration: ProConfiguration) {
        freeLimitPerProvider =
            configuration.freeAccountLimitPerProvider
    }

    init(freeLimitPerProvider: Int) {
        self.freeLimitPerProvider = freeLimitPerProvider
    }

    /// `existingProviderIDs` holds one entry per signed-in account.
    func canAddAccount(
        providerID: String,
        existingProviderIDs: [String],
        isPro: Bool
    ) -> Bool {
        isPro
            || existingProviderIDs.filter { $0 == providerID }
                .count < freeLimitPerProvider
    }
}
