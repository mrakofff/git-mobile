import Foundation
import Testing
@testable import GitMobile

@Suite("Account accent theme store")
struct AccountAccentThemeStoreTests {
    @Test(
        "Distinguishes accounts on different hosts",
        arguments: [
            ("gitlab.example.com", 7),
            ("gitlab.other.com", 7),
            ("gitlab.example.com", 8),
        ]
    )
    func distinguishesAccounts(
        host: String,
        userID: Int
    ) throws {
        let defaults = try Self.ephemeralDefaults()
        let accountID = try Self.makeAccountID(
            host: host,
            userID: userID
        )
        let store = AccountAccentThemeStore(
            defaults: defaults
        )

        store.setTheme(.purple, for: accountID)
        store.load(for: accountID)

        #expect(store.theme == .purple)
    }

    @Test("Keeps separate picks per account")
    func keepsSeparatePicks() throws {
        let defaults = try Self.ephemeralDefaults()
        let free = try Self.makeAccountID(
            host: "gitlab.example.com",
            userID: 7
        )
        let work = try Self.makeAccountID(
            host: "gitlab.example.com",
            userID: 8
        )
        let store = AccountAccentThemeStore(
            defaults: defaults
        )

        store.setTheme(.blue, for: free)
        store.setTheme(.orange, for: work)

        let reader = AccountAccentThemeStore(
            defaults: defaults
        )
        reader.load(for: free)
        #expect(reader.theme == .blue)

        reader.load(for: work)
        #expect(reader.theme == .orange)
    }

    @Test("Load without a pick inherits the app default")
    func loadWithoutPickInherits() throws {
        let defaults = try Self.ephemeralDefaults()
        let accountID = try Self.makeAccountID(
            host: "gitlab.example.com",
            userID: 7
        )
        let store = AccountAccentThemeStore(
            defaults: defaults
        )

        store.load(for: accountID)

        #expect(store.theme == .default)
    }

    @Test("Remove clears the stored pick")
    func removeClearsPick() throws {
        let defaults = try Self.ephemeralDefaults()
        let accountID = try Self.makeAccountID(
            host: "gitlab.example.com",
            userID: 7
        )
        let store = AccountAccentThemeStore(
            defaults: defaults
        )
        store.setTheme(.pink, for: accountID)

        AccountAccentThemeStore.remove(
            for: accountID,
            in: defaults
        )
        store.load(for: accountID)

        #expect(store.theme == .default)
    }
}

private extension AccountAccentThemeStoreTests {
    static func makeAccountID(
        host: String,
        userID: Int
    ) throws(GitLabHostError) -> GitLabAccountID {
        GitLabAccountID(
            host: try GitLabHost(host),
            userID: userID
        )
    }

    static func ephemeralDefaults()
        throws -> UserDefaults
    {
        let suiteName = "account-accent-tests."
            + UUID().uuidString
        let defaults = try #require(
            UserDefaults(suiteName: suiteName)
        )
        defer {
            defaults.removePersistentDomain(
                forName: suiteName
            )
        }
        return defaults
    }
}
