import SwiftUI

/// User-selected app appearance: follow the system, or force one
/// scheme. Stored in `UserDefaults` so the choice survives launches.
nonisolated enum AppearanceSetting: String, CaseIterable, Sendable {
    case system
    case light
    case dark

    static let `default`: Self = .system

    var title: String {
        switch self {
        case .system:
            "System"
        case .light:
            "Light"
        case .dark:
            "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system:
            nil
        case .light:
            .light
        case .dark:
            .dark
        }
    }
}

@MainActor
@Observable
final class GlabAppearanceStore {
    private(set) var appearance: AppearanceSetting

    private let defaults: UserDefaults
    nonisolated private static let storageKey =
        // Historical key: renaming it resets users' choices.
        "GlabAppearance"

    nonisolated static func storedAppearance(
        in defaults: UserDefaults = .standard
    ) -> AppearanceSetting {
        defaults
            .string(forKey: Self.storageKey)
            .flatMap(AppearanceSetting.init(rawValue:))
            ?? .default
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.appearance = Self.storedAppearance(
            in: defaults
        )
    }

    func setAppearance(_ appearance: AppearanceSetting) {
        self.appearance = appearance
        defaults.set(
            appearance.rawValue,
            forKey: Self.storageKey
        )
    }
}
