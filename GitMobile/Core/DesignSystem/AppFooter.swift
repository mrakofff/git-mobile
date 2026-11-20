import SwiftUI

struct AppFooter: View {
    @State private var showsRepositoryPage = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("Made with ❤️ by \(GitLabAppBranding.repositoryOwner) · v\(appVersion)")
                    .font(.appCaption)
                    .foregroundStyle(.secondary)

                Button {
                    showsRepositoryPage = true
                } label: {
                    Image("GitHubMark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("View \(GitLabAppBranding.appName) on GitHub")
                .accessibilityIdentifier("app.githubLink")
            }

            Text(ProviderDisclaimer.globalNotice())
                .font(.appCaption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $showsRepositoryPage) {
            GitLabInAppSafariScene(url: GitLabAppBranding.repositoryURL)
        }
    }

    private var appVersion: String {
        Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "1.0"
    }
}
