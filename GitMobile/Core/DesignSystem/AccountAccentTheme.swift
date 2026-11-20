import SwiftUI

/// Consumer-chosen accent for one account: either inherit the global
/// app accent or pin an override, so multiple signed-in accounts are
/// visually distinguishable at a glance.
nonisolated enum AccountAccentTheme: String, Codable, CaseIterable, Sendable {
    case inherit
    case orange
    case blue
    case green
    case purple
    case pink
    case red
    case teal
    case indigo

    static let `default`: Self = .inherit

    var title: String {
        switch self {
        case .inherit:
            "App default"
        case .orange:
            "Orange"
        case .blue:
            "Blue"
        case .green:
            "Green"
        case .purple:
            "Purple"
        case .pink:
            "Pink"
        case .red:
            "Red"
        case .teal:
            "Teal"
        case .indigo:
            "Indigo"
        }
    }

    /// The accent color behind the picked case, or nil to follow the
    /// global app accent.
    var accentColor: Color? {
        switch self {
        case .inherit:
            nil
        case .orange:
            .orange
        case .blue:
            .blue
        case .green:
            .green
        case .purple:
            .purple
        case .pink:
            .pink
        case .red:
            .red
        case .teal:
            .teal
        case .indigo:
            .indigo
        }
    }
}

/// Stores per-account accent picks in `UserDefaults`, keyed by the
/// account's stable identity string.
@MainActor
@Observable
final class AccountAccentThemeStore {
    private(set) var theme: AccountAccentTheme = .default

    private let defaults: UserDefaults

    nonisolated private static let keyPrefix = "AccountAccentTheme."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Loads the pick for the given account; resets to `inherit`
    /// unless the account has an explicit choice.
    func load(for accountID: GitLabAccountID) {
        theme = Self.storedTheme(
            for: accountID,
            in: defaults
        )
    }

    func setTheme(_ theme: AccountAccentTheme, for accountID: GitLabAccountID) {
        self.theme = theme
        defaults.set(
            theme.rawValue,
            forKey: Self.storageKey(for: accountID)
        )
    }

    /// Removes the stored pick when the account is deleted.
    static func remove(
        for accountID: GitLabAccountID,
        in defaults: UserDefaults = .standard
    ) {
        defaults.removeObject(forKey: storageKey(for: accountID))
    }

    nonisolated private static func storageKey(
        for accountID: GitLabAccountID
    ) -> String {
        keyPrefix + accountID.storageIdentifier
    }

    nonisolated private static func storedTheme(
        for accountID: GitLabAccountID,
        in defaults: UserDefaults
    ) -> AccountAccentTheme {
        defaults
            .string(forKey: storageKey(for: accountID))
            .flatMap(AccountAccentTheme.init(rawValue:))
            ?? .default
    }
}
