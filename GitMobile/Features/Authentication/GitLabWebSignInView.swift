import SwiftUI

/// Mirror of the GitHub Device Flow sheet for GitLab web sign-in: the
/// sheet opens quietly, a single Sign in button launches the browser
/// flow, and the token path stays one tap away at the bottom.
struct GitLabWebSignInScene: View {
    private let model: GitLabOAuthSignInModel
    private let appSession: AppSession
    private let showsCancelButton: Bool

    init(
        appSession: AppSession,
        model: GitLabOAuthSignInModel,
        showsCancelButton: Bool = false
    ) {
        self.model = model
        self.appSession = appSession
        self.showsCancelButton = showsCancelButton
    }

    var body: some View {
        GitLabWebSignInView(
            model: model,
            appSession: appSession,
            showsCancelButton: showsCancelButton
        )
    }
}

struct GitLabWebSignInView: View {
    @Bindable var model: GitLabOAuthSignInModel
    let appSession: AppSession
    let showsCancelButton: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var showsTokenFallback = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    introduction

                    if let failure = model.failure {
                        failureCallout(failure)
                    }

                    startButton

                    tokenFallbackButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .background(Color.appCanvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Sign in with GitLab")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                if showsCancelButton {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            dismiss()
                        }
                    }
                }
            }
            .sheet(isPresented: $showsTokenFallback) {
                PersonalAccessTokenSignInScene(
                    appSession: appSession,
                    provider: .gitlab,
                    showsCancelButton: true
                )
                .presentationDragIndicator(.visible)
            }
        }
    }

    private var introduction: some View {
        HStack(alignment: .top, spacing: 14) {
            Image("GitLabLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 40, height: 40)
                .clipShape(.rect(cornerRadius: 10))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text("Connect your GitLab account")
                    .font(.appTitle3.bold())

                Text("Approve the sign-in in your browser — passwords, 2FA, and SSO never reach \(GitLabAppBranding.appName).")
                    .font(.appSubheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
            }
        }
    }

    private func failureCallout(
        _ failure: GitLabOAuthSignInFailure
    ) -> some View {
        Label {
            Text(failure.description)
                .font(.appCallout)
                .fixedSize(
                    horizontal: false,
                    vertical: true
                )
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .foregroundStyle(.red)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.red.opacity(0.1),
            in: .rect(cornerRadius: 16)
        )
        .accessibilityIdentifier("oauth.webError")
    }

    private var startButton: some View {
        Button {
            Task {
                await model.signIn()
            }
        } label: {
            HStack(spacing: 8) {
                if model.isSubmitting {
                    ProgressView()
                        .tint(.white)
                }
                Text("Sign in")
                    .font(.appHeadline)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 30)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .tint(Color.accentColor)
        .disabled(!model.canSubmit)
        .accessibilityIdentifier("oauth.webStart")
    }

    private var tokenFallbackButton: some View {
        Button {
            showsTokenFallback = true
        } label: {
            Text("Use a personal access token instead")
                .font(.appCallout.weight(.semibold))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .foregroundStyle(.secondary)
        .disabled(model.isSubmitting)
        .accessibilityIdentifier("oauth.webTokenFallback")
    }
}

#Preview {
    GitLabWebSignInScene(
        appSession: AppSession(
            credentialStore: InMemoryGitLabCredentialStore()
        ),
        model: GitLabOAuthSignInModel(
            authenticator: StubGitLabOAuthAuthenticator(),
            appSession: AppSession(
                credentialStore: InMemoryGitLabCredentialStore()
            ),
            applicationIDStore: UserDefaultsGitLabOAuthApplicationIDStore(),
            gitLabDotComApplicationID: nil
        )
    )
}

private struct StubGitLabOAuthAuthenticator: GitLabOAuthAuthenticating {
    func authenticate(
        configuration: GitLabOAuthConfiguration
    ) async throws(GitLabOAuthSignInError) -> GitLabStoredSession {
        // Preview-only stub: blocks forever, the preview never
        // completes sign-in.
        while true {
            try? await Task.sleep(for: .seconds(3600))
        }
    }
}
