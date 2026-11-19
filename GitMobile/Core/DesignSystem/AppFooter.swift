import SwiftUI

struct AppFooter: View {
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text("Made with ❤️ by")
                    .font(.appCaption)
                    .foregroundStyle(.secondary)

                Link(destination: repositoryURL) {
                    Text(repositoryOwner)
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .underline()
                }
                .accessibilityLabel("View \(appName) on GitHub")
                .accessibilityIdentifier("app.githubLink")
            }

            Text("v\(appVersion)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            Text(ProviderDisclaimer.globalNotice())
                .font(.appCaption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
    }

    /// Shown in the footer; kept in one place so rebranding touches a
    /// single constant.
    private var repositoryOwner: String {
        GitLabAppBranding.repositoryOwner
    }

    private var appName: String {
        GitLabAppBranding.appName
    }

    private var appVersion: String {
        Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "1.0"
    }

    private var repositoryURL: URL {
        GitLabAppBranding.repositoryURL
    }
}
