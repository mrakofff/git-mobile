import SwiftUI

private struct ProviderManifestEnvironmentKey:
    EnvironmentKey
{
    static let defaultValue: ProviderManifest =
        GitLabProvider.manifest
}

extension EnvironmentValues {
    /// The manifest of the signed-in provider, for views deep in a
    /// feature that gate controls on a horizon without threading the
    /// manifest through every initializer.
    var providerManifest: ProviderManifest {
        get {
            self[ProviderManifestEnvironmentKey.self]
        }
        set {
            self[ProviderManifestEnvironmentKey.self] =
                newValue
        }
    }
}

/// Provider mark for "open on the web" toolbar links.
struct ProviderLogoMark: View {
    let manifest: ProviderManifest

    var body: some View {
        if manifest.id == GitLabProvider.manifest.id {
            GitLabLogoMark()
        } else {
            Image("GitHubMark")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
        }
    }
}
