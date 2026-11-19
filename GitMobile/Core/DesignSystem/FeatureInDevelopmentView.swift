import SwiftUI

/// Placeholder for a feature that is not available for the current
/// provider yet: entry points are hidden, but deep links and stale
/// state can still land here — show what happened instead of a bare
/// error.
struct FeatureInDevelopmentView: View {
    var featureTitle: String?

    var body: some View {
        ContentUnavailableView {
            Label(
                featureTitle ?? "Feature in development",
                systemImage: "hammer.fill"
            )
        } description: {
            Text("Coming in a future update.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appCanvas)
        .accessibilityIdentifier("featureInDevelopment")
    }
}

#Preview {
    FeatureInDevelopmentView(featureTitle: "Todos")
}
