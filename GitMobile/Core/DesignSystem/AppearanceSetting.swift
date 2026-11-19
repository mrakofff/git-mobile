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
final class AppAppearanceStore {
    private(set) var appearance: AppearanceSetting

    private let defaults: UserDefaults

    /// The pre-rename key still receives the newest value so users
    /// who set an appearance before the rename keep their choice.
    nonisolated private static let legacyStorageKey = "GlabAppearance"
    nonisolated private static let storageKey = "AppAppearance"

    nonisolated static func storedAppearance(
        in defaults: UserDefaults = .standard
    ) -> AppearanceSetting {
        defaults
            .string(forKey: Self.storageKey)
            .or(defaults.string(forKey: Self.legacyStorageKey))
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
        // Drop the pre-rename key once the value migrates over.
        defaults.removeObject(forKey: Self.legacyStorageKey)
    }
}

private extension Optional where Wrapped == String {
    /// Returns the fallback when the receiver is nil.
    nonisolated func or(_ fallback: String?) -> String? {
        self ?? fallback
    }
}
