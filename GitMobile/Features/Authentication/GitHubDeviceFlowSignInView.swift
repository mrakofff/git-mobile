import SwiftUI

struct GitHubDeviceFlowSignInScene: View {
    @State private var model: GitHubDeviceFlowSignInModel
    private let showsCancelButton: Bool
    private let showsTokenFallback: Bool

    init(
        appSession: AppSession,
        showsCancelButton: Bool = false,
        showsTokenFallback: Bool = true
    ) {
        let transport = URLSessionGitLabHTTPTransport()
        let deviceFlow = GitHubDeviceFlowClient(transport: transport)
        let authenticator = GitHubDeviceFlowAuthenticator(
            deviceFlow: deviceFlow,
            transport: transport
        )
        self.showsCancelButton = showsCancelButton
        self.showsTokenFallback = showsTokenFallback
        _model = State(
            initialValue: GitHubDeviceFlowSignInModel(
                deviceFlow: deviceFlow,
                authenticator: authenticator,
                appSession: appSession,
                bakedInClientID: GitHubDeviceFlowRuntimeConfiguration
                    .githubComClientID()
            )
        )
    }

    var body: some View {
        GitHubDeviceFlowSignInView(
            model: model,
            showsCancelButton: showsCancelButton,
            showsTokenFallback: showsTokenFallback
        )
    }
}

struct GitHubDeviceFlowSignInView: View {
    @Bindable var model: GitHubDeviceFlowSignInModel
    let showsCancelButton: Bool
    let showsTokenFallback: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var showsVerificationPage: VerificationPage?
    @State private var showsTokenFallbackSheet = false
    @State private var copiedCode = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    introduction

                    if model.deviceFlowState.isRunning {
                        codeCard
                    } else if model.isConfigured {
                        if let failure = model.failure {
                            failureCallout(failure)
                        }

                        startButton
                    } else {
                        unconfiguredNotice
                    }

                    if showsTokenFallback {
                        tokenFallbackButton
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .background(Color.appCanvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Sign in with GitHub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                if showsCancelButton {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            model.cancel()
                            dismiss()
                        }
                    }
                }
            }
            .sheet(item: $showsVerificationPage) { page in
                GitLabInAppSafariScene(url: page.url)
            }
            .sheet(isPresented: $showsTokenFallbackSheet) {
                PersonalAccessTokenSignInScene(
                    appSession: model.appSession,
                    provider: .github,
                    showsCancelButton: true
                )
                .presentationDragIndicator(.visible)
            }
        }
        .onDisappear {
            model.cancel()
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

                Text("Approve the sign-in in your browser — no password ever reaches \(GitLabAppBranding.appName).")
                    .font(.appSubheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
            }
        }
    }

    /// Shown when the build has no GitHub App baked in: Device Flow
    /// cannot start, so the sheet points at the token path instead.
    private var unconfiguredNotice: some View {
        Label {
            Text("This build has no GitHub App registered for device sign-in. Use a personal access token below.")
                .font(.appCallout)
                .fixedSize(
                    horizontal: false,
                    vertical: true
                )
        } icon: {
            Image(systemName: "info.circle")
        }
        .foregroundStyle(.secondary)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.appRaisedSurface.opacity(0.6),
            in: .rect(cornerRadius: 16)
        )
        .accessibilityIdentifier("deviceFlow.unconfigured")
    }

    /// Running state: the code to type, the link to open, and the
    /// waiting indicator.
    private var codeCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let userCode = model.userCode {
                Label("Enter this code", systemImage: "literal")
                    .font(.appHeadline)

                HStack {
                    Text(userCode)
                        .font(.system(.title2, design: .monospaced).bold())
                        .textSelection(.enabled)

                    Spacer(minLength: 8)

                    Button {
                        UIPasteboard.general.string = userCode
                        copiedCode = true
                    } label: {
                        Label(
                            copiedCode ? "Copied" : "Copy",
                            systemImage: copiedCode ? "checkmark" : "doc.on.doc"
                        )
                        .font(.appSubheadline.weight(.semibold))
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .accessibilityIdentifier("deviceFlow.copyCode")
                }
                .padding(12)
                .background(
                    Color.appRaisedSurface,
                    in: .rect(cornerRadius: 12)
                )

                Button {
                    if let url = model.verificationURI {
                        showsVerificationPage = VerificationPage(url: url)
                    }
                } label: {
                    HStack {
                        Text("Enter the code at github.com\(verificationPath)")
                            .font(.appCallout.weight(.semibold))
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 8)

                        Image(systemName: "arrow.up.right")
                            .font(.appFootnote.bold())
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .accessibilityIdentifier("deviceFlow.openVerification")

                Divider()

                HStack(spacing: 10) {
                    ProgressView()

                    Text("Waiting for authorization…")
                        .font(.appSubheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.top, 6)
    }

    private var verificationPath: String {
        model.verificationURI.map { $0.path } ?? "/login/device"
    }


    private func failureCallout(
        _ failure: GitHubDeviceFlowSignInFailure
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
        .accessibilityIdentifier("deviceFlow.error")
    }

    private var startButton: some View {
        Button {
            model.start()
        } label: {
            HStack(spacing: 8) {
                if model.isStarting {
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
        .disabled(!model.canStart)
        .accessibilityIdentifier("deviceFlow.start")
    }

    private var tokenFallbackButton: some View {
        Button {
            showsTokenFallbackSheet = true
        } label: {
            Text("Use a personal access token instead")
                .font(.appCallout.weight(.semibold))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .foregroundStyle(.secondary)
        .disabled(model.isWaitingForAuthorization)
        .accessibilityIdentifier("deviceFlow.tokenFallback")
    }
}

private struct VerificationPage: Identifiable {
    let url: URL

    var id: URL { url }
}
