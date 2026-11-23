import SwiftUI

struct PersonalAccessTokenSignInScene: View {
    @State private var model: PersonalAccessTokenSignInModel
    private let showsCancelButton: Bool
    private let showsReconnectBanner: Bool

    init(
        appSession: AppSession,
        provider: PatSignInProvider = .gitlab,
        showsCancelButton: Bool = false,
        showsReconnectBanner: Bool = false
    ) {
        let authenticator = GitLabPersonalAccessTokenAuthenticator(
            transport: URLSessionGitLabHTTPTransport()
        )
        self.showsCancelButton = showsCancelButton
        self.showsReconnectBanner = showsReconnectBanner
        _model = State(
            initialValue: PersonalAccessTokenSignInModel(
                authenticator: authenticator,
                appSession: appSession,
                provider: provider
            )
        )
    }

    var body: some View {
        PersonalAccessTokenSignInView(
            model: model,
            showsCancelButton: showsCancelButton,
            showsReconnectBanner: showsReconnectBanner
        )
    }
}

struct PersonalAccessTokenSignInView: View {
    private enum Field: Hashable {
        case instanceURL
        case token
    }

    @Bindable var model: PersonalAccessTokenSignInModel
    let showsCancelButton: Bool
    let showsReconnectBanner: Bool

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?
    @State private var signInTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if showsReconnectBanner {
                        reconnectBanner
                    }

                    introduction
                    if model.provider == .gitlab {
                        instanceCard
                    }
                    tokenCard

                    if let failure = model.failure {
                        failureCallout(failure)
                    }

                    signInButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .background(Color.appCanvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Sign in with a token")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                if showsCancelButton {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            cancelSignIn()
                            dismiss()
                        }
                    }
                }
            }
        }
        .onDisappear {
            cancelSignIn()
        }
    }

    private var reconnectBanner: some View {
        Label {
            Text("Reconnect to refresh your session.")
                .font(.appCallout)
                .fixedSize(
                    horizontal: false,
                    vertical: true
                )
        } icon: {
            Image(systemName: "arrow.clockwise.circle.fill")
        }
        .foregroundStyle(.orange)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.orange.opacity(0.12),
            in: .rect(cornerRadius: 16)
        )
        .accessibilityIdentifier("signIn.reconnectBanner")
    }

    private var introduction: some View {
        HStack(alignment: .top, spacing: 14) {
            providerLogo
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text(
                    model.provider == .github
                        ? "Connect your GitHub account"
                        : "Connect your GitLab account"
                )
                .font(.appTitle3.bold())

                Text(introductionCopy)
                    .font(.appSubheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
            }
        }
    }

    private var providerLogo: some View {
        Group {
            if model.provider == .github {
                Image("GitHubMark")
                    .resizable()
                    .scaledToFit()
            } else {
                Image("GitLabLogo")
                    .resizable()
                    .scaledToFit()
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(.rect(cornerRadius: 10))
    }

    private var introductionCopy: String {
        // SPIKE: the GitHub option exercises the read-only spike
        // horizon (repos, files, commits); every other capability
        // surfaces "unavailable" stubs for now.
        if model.provider == .github {
            "Read-only preview: browse repositories, files, and commits."
        } else {
            "Use a personal access token when web sign-in is unavailable "
                + "or your GitLab administrator has not registered \(AppBranding.appName)."
        }
    }

    private var instanceCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("GitLab instance", systemImage: "server.rack")
                .font(.appHeadline)

            TextField(
                model.isGitLabDotCom ? "gitlab.com" : model.hostDisplayURL,
                text: $model.customInstanceURL,
                prompt: Text("gitlab.com")
            )
            .focused($focusedField, equals: .instanceURL)
            .keyboardType(.URL)
            .textContentType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.next)
            .onSubmit {
                focusedField = .token
            }
            .accessibilityLabel("GitLab instance URL")
            .accessibilityIdentifier("signIn.instanceURL")

            Text("Blank signs in to gitlab.com; a host selects a self-managed instance. HTTPS with a system-trusted certificate is required.")
                .font(.appFootnote)
                .foregroundStyle(.secondary)
                .fixedSize(
                    horizontal: false,
                    vertical: true
                )
        }
        .signInCard()
    }

    private var tokenCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Access token / API key", systemImage: "key.fill")
                .font(.appHeadline)

            SecureField("Personal access token", text: $model.token)
                .focused($focusedField, equals: .token)
                .textContentType(.password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .privacySensitive()
                .onSubmit {
                    submitIfPossible()
                }
                .accessibilityIdentifier("signIn.token")

            Divider()

            if model.provider == .github {
                VStack(alignment: .leading, spacing: 10) {
                    scopeRow(
                        scope: "repo (classic) or Contents: read (fine-grained)",
                        detail: "Read-only repository access for the spike",
                        symbol: "eye.fill",
                        color: .secondary
                    )
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    scopeRow(
                        scope: "api",
                        detail: "Full access, including completing Todos",
                        symbol: "checkmark.shield.fill",
                        color: .green
                    )
                    scopeRow(
                        scope: "read_api",
                        detail: "Browse-only; changes are disabled",
                        symbol: "eye.fill",
                        color: .secondary
                    )
                }
            }

            if let setupURL = model.personalAccessTokenSetupURL {
                Link(destination: setupURL) {
                    Label(
                        "Create a personal access token",
                        systemImage: "arrow.up.right"
                    )
                    .font(.appCallout.weight(.semibold))
                }
                .accessibilityIdentifier("signIn.createToken")
            } else if !model.isGitLabDotCom {
                Text("Enter a valid HTTPS instance to create a token there.")
                    .font(.appFootnote)
                    .foregroundStyle(.secondary)
            }
        }
        .signInCard()
    }

    private func scopeRow(
        scope: String,
        detail: String,
        symbol: String,
        color: Color
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .frame(width: 20)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(scope)
                    .font(.callout.monospaced().weight(.semibold))
                Text(detail)
                    .font(.appFootnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
            }
        }
    }

    private func failureCallout(
        _ failure: PersonalAccessTokenSignInFailure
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
        .accessibilityIdentifier("signIn.error")
    }

    private var signInButton: some View {
        Button {
            startSignIn()
        } label: {
            ZStack {
                Text(model.provider == .github ? "Connect GitHub" : "Connect GitLab")
                    .opacity(model.isSubmitting ? 0 : 1)

                if model.isSubmitting {
                    ProgressView()
                }
            }
            .font(.appHeadline)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 30)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .tint(Color.accentColor)
        .disabled(!model.canSubmit)
        .accessibilityLabel(
            model.isSubmitting
                ? "Connecting"
                : (model.provider == .github ? "Connect GitHub" : "Connect GitLab")
        )
        .accessibilityIdentifier("signIn.submit")
    }

    private func submitIfPossible() {
        guard model.canSubmit else {
            return
        }

        startSignIn()
    }

    private func startSignIn() {
        focusedField = nil
        signInTask?.cancel()
        signInTask = Task {
            await model.signIn()
            signInTask = nil
        }
    }

    private func cancelSignIn() {
        signInTask?.cancel()
        signInTask = nil
    }
}

extension View {
    /// Shared card style for the sign-in sheets (PAT, Device Flow).
    func signInCard() -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color.appRaisedSurface,
                in: .rect(cornerRadius: 20)
            )
    }
}

#Preview {
    PersonalAccessTokenSignInScene(
        appSession: AppSession(
            credentialStore: InMemoryGitLabCredentialStore()
        )
    )
}
