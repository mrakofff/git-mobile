import Foundation
import Observation

/// Holds an in-app destination requested by an extension (widget or
/// control) until the UI consumes it. The Pro gate is applied once, at
/// `receive`: a non-Pro user is sent to the paywall instead of the
/// destination.
@MainActor
@Observable
final class AppActionRouter {
    /// A gated action waiting for the shell or Home to navigate.
    private(set) var pending: SharedAppAction?
    var showsPaywall = false

    func receive(
        _ action: SharedAppAction,
        isProActive: Bool
    ) {
        guard isProActive, action != .paywall else {
            pending = nil
            showsPaywall = true
            return
        }
        pending = action
    }

    func consume() {
        pending = nil
    }
}
