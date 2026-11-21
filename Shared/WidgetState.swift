import Foundation

/// What a widget shows, decided from the Pro flag and the snapshots the
/// app wrote. Pure so the gate and the account choice are testable
/// without WidgetKit.
nonisolated enum WidgetState: Equatable, Sendable {
    /// Pro is not active: show the compact Pro placeholder.
    case proRequired
    /// No readable snapshot yet (never synced, signed out, or an
    /// unknown schema): show the "open the app" placeholder.
    case noSnapshot
    case content(SharedSnapshot)

    /// `preferredAccountID` is the widget's account choice; when it is
    /// unset or no longer exists, the freshest snapshot wins.
    static func resolve(
        isProActive: Bool,
        snapshots: [SharedSnapshot],
        preferredAccountID: String?
    ) -> WidgetState {
        guard isProActive else {
            return .proRequired
        }
        let chosen =
            snapshots.first { $0.accountID == preferredAccountID }
            ?? snapshots.max { $0.generatedAt < $1.generatedAt }
        return chosen.map(WidgetState.content) ?? .noSnapshot
    }
}
