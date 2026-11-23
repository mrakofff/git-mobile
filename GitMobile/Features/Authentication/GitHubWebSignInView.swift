import SwiftUI

/// The single GitHub sign-in sheet, in priority order: the web flow
/// (Authorization Code + PKCE) when the build bakes in the client
/// secret, the shared token form, and the code-based Device Flow as
/// the last fallback — one entry point, options inside it.
struct GitHubWebSignInScene: View {
    @State private var model: GitHubOAuthSignInModel
    private let showsCancelButton: Bool

    init(
        appSession: AppSession,
        showsCancelButton: Bool = false
    ) {
        let transport = URLSessionGitLabHTTPTransport()
        let tokenClient = GitHubOAuthTokenClient(
            transport: transport,
            clientSecret: GitHubDeviceFlowRuntimeConfiguration
                .githubComClientSecret()
        )
        let authenticator = GitHubOAuthAuthenticator(
            pkceGenerator: GitLabOAuthPKCEGenerator(
                randomBytesProvider: SystemGitLabOAuthRandomBytesProvider()
            ),
            tokenExchanger: tokenClient,
            transport: transport,
            webAuthenticator:
                ASWebAuthenticationSessionGitLabOAuthAuthenticator()
        )
        self.showsCancelButton = showsCancelButton
        _model = State(
            initialValue: GitHubOAuthSignInModel(
                authenticator: authenticator,
                appSession: appSession,
                webFlowConfiguration: GitHubOAuthSignInModel
                    .webFlowConfiguration
            )
        )
    }

    var body: some View {
        GitHubWebSignInView(model: model, showsCancelButton: showsCancelButton)
    }
}

struct GitHubWebSignInView: View {
    @Bindable var model: GitHubOAuthSignInModel
    let showsCancelButton: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var showsTokenFallback = false
    @State private var showsDeviceFlowFallback = false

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

                    deviceFlowFallbackButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .background(Color.appCanvas)
            .navigationTitle("Sign in with GitHub")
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
                    appSession: model.appSession,
                    provider: .github,
                    showsCancelButton: true
                )
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showsDeviceFlowFallback) {
                GitHubDeviceFlowSignInScene(
                    appSession: model.appSession,
                    showsCancelButton: true
                )
                .presentationDragIndicator(.visible)
            }
        }
    }

    private var introduction: some View {
        HStack(alignment: .top, spacing: 14) {
            Image("GitHubMark")
                .resizable()
                .scaledToFit()
                .frame(width: 40, height: 40)
                .clipShape(.rect(cornerRadius: 10))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text("Connect your GitHub account")
                    .font(.appTitle3.bold())

                Text("Approve the sign-in in your browser — no password ever reaches \(AppBranding.appName).")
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
        _ failure: GitHubWebSignInFailure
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
        .accessibilityIdentifier("deviceFlow.webError")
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
        .accessibilityIdentifier("deviceFlow.webStart")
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
        .accessibilityIdentifier("deviceFlow.webTokenFallback")
    }

    private var deviceFlowFallbackButton: some View {
        Button {
            showsDeviceFlowFallback = true
        } label: {
            Text("Use the code-based sign-in instead")
                .font(.appCallout.weight(.semibold))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .foregroundStyle(.secondary)
        .disabled(model.isSubmitting)
        .accessibilityIdentifier("deviceFlow.webCodeFallback")
    }
}

#Preview {
    GitHubWebSignInScene(
        appSession: AppSession(
            credentialStore: InMemoryGitLabCredentialStore()
        )
    )
}
