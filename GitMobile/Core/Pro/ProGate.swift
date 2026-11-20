import SwiftUI

/// Shows the paywall instead of the wrapped feature until Pro is
/// active. Use on Pro-only screens; free screens are never gated.
private struct RequiresProModifier: ViewModifier {
    @Environment(ProEntitlementStore.self) private var store

    func body(content: Content) -> some View {
        if store.isProActive {
            content
        } else {
            ProPaywallView()
        }
    }
}

extension View {
    func requiresPro() -> some View {
        modifier(RequiresProModifier())
    }
}
