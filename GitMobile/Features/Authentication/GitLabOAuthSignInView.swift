import SwiftUI

struct GitLabOAuthSignInScene: View {
    @State private var model: GitLabOAuthSignInModel
    private let appSession: AppSession
    private let authenticationMessage: String?

    init(
        appSession: AppSession,
        authenticationMessage: String? = nil
    ) {
        let transport = URLSessionGitLabHTTPTransport()
        let tokenClient = GitLabOAuthTokenClient(transport: transport)
        let authenticator = GitLabOAuthAuthenticator(
            pkceGenerator: GitLabOAuthPKCEGenerator(
                randomBytesProvider: SystemGitLabOAuthRandomBytesProvider()
            ),
            tokenExchanger: tokenClient,
            transport: transport,
            webAuthenticator:
                ASWebAuthenticationSessionGitLabOAuthAuthenticator()
        )

        self.appSession = appSession
        self.authenticationMessage = authenticationMessage
        _model = State(
            initialValue: GitLabOAuthSignInModel(
                authenticator: authenticator,
                appSession: appSession,
                applicationIDStore:
                    UserDefaultsGitLabOAuthApplicationIDStore(),
                gitLabDotComApplicationID:
                    GitLabOAuthRuntimeConfiguration
                        .gitLabDotComApplicationID()
            )
        )
    }

    var body: some View {
        GitLabOAuthSignInView(
            model: model,
            appSession: appSession,
            authenticationMessage: authenticationMessage
        )
    }
}

struct GitLabOAuthSignInView: View {
    @Bindable var model: GitLabOAuthSignInModel
    let appSession: AppSession
    let authenticationMessage: String?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var tokenSignInSheet: TokenSignInSheet?
    @State private var showsGitHubDeviceFlow = false
    @State private var showsGitLabWebSignIn = false
    @State private var showsPrivacyAndAccess = false
    @State private var showsSelfManagedSignIn = false
    @State private var showsRepositoryPage: RepositoryPage?

    var body: some View {
        NavigationStack {
            ZStack {
                backdrop

                GeometryReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            brand

                            VStack(spacing: 18) {
                                if let authenticationMessage {
                                    authenticationNotice(
                                        authenticationMessage
                                    )
                                }

                                if let failure = model.failure {
                                    failureCallout(failure)
                                }

                                signInSection
                            }
                            .padding(
                                .top,
                                dynamicTypeSize.isAccessibilitySize
                                    ? 28
                                    : 40
                            )

                            Spacer(minLength: 28)

                            signInFooter
                        }
                        .frame(
                            maxWidth: .infinity,
                            minHeight: proxy.size.height,
                            alignment: .top
                        )
                        .padding(
                            .horizontal,
                            dynamicTypeSize.isAccessibilitySize
                                ? 20
                                : 24
                        )
                        .padding(.top, 20)
                        .padding(.bottom, 14)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showsSelfManagedSignIn) {
                SelfManagedGitLabOAuthView(model: model)
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $tokenSignInSheet) { sheet in
                PersonalAccessTokenSignInScene(
                    appSession: appSession,
                    provider: sheet.provider,
                    showsCancelButton: true
                )
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showsGitHubDeviceFlow) {
                GitHubDeviceFlowSignInScene(
                    appSession: appSession,
                    showsCancelButton: true
                )
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showsGitLabWebSignIn) {
                GitLabWebSignInScene(
                    appSession: appSession,
                    model: model,
                    showsCancelButton: true
                )
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showsPrivacyAndAccess) {
                GitLabPrivacyAndAccessSheet(
                    presentation: .oauthSignIn
                )
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $showsRepositoryPage) { page in
                GitLabInAppSafariScene(url: page.url)
            }
        }
    }

    private var backdrop: some View {
        ZStack {
            Color.appSurface

            RadialGradient(
                colors: [
                    Color.appBrandWarm.opacity(
                        colorScheme == .dark ? 0.22 : 0.13
                    ),
                    .clear,
                ],
                center: UnitPoint(x: 0.02, y: 0.04),
                startRadius: 0,
                endRadius: 300
            )

            RadialGradient(
                colors: [
                    Color(
                        red: 0.46,
                        green: 0.20,
                        blue: 0.58
                    )
                    .opacity(colorScheme == .dark ? 0.20 : 0.10),
                    .clear,
                ],
                center: UnitPoint(x: 1.0, y: 0.62),
                startRadius: 0,
                endRadius: 360
            )
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var brand: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 14) {
                brandLogo
                brandCopy
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        } else {
            HStack(spacing: 16) {
                brandLogo
                brandCopy
                Spacer(minLength: 0)
            }
        }
    }

    private var brandLogo: some View {
        Image("AppLogo")
            .resizable()
            .scaledToFit()
            .frame(
                width: dynamicTypeSize.isAccessibilitySize ? 72 : 82,
                height: dynamicTypeSize.isAccessibilitySize ? 72 : 82
            )
            .clipShape(.rect(cornerRadius: 20))
            .shadow(
                color: Color.appBrandWarm.opacity(
                    colorScheme == .dark ? 0.22 : 0.12
                ),
                radius: 20,
                y: 8
            )
            .accessibilityHidden(true)
    }

    private var brandCopy: some View {
        VStack(
            alignment:
                dynamicTypeSize.isAccessibilitySize
                    ? .center
                    : .leading,
            spacing: 3
        ) {
            Text(GitLabAppBranding.appName)
                .font(.appLargeTitle.bold())

            Text("Your GitLab, in your pocket.")
                .font(.appHeadline)

            Text("Independent client for iPhone")
                .font(.appSubheadline)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var signInSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sign in")
                    .font(.appTitle2.bold())

                Text("Choose where your account lives.")
                    .font(.appSubheadline)
                    .foregroundStyle(.secondary)
            }

            actionButtons

            otherWaysDisclosure

            privacyAndSecurityButton
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actionButtons: some View {
        providerPillRow
    }

    private var providerPillRow: some View {
        VStack(spacing: 0) {
            gitLabDotComButton
            rowDivider
            githubButton
            rowDivider
            jiraRow
        }
        .background(Color.appRaisedSurface, in: .rect(cornerRadius: 16))
        .frame(maxWidth: .infinity)
    }

    private var rowDivider: some View {
        Divider()
            .padding(.leading, 50)
    }

    /// Placeholder: Jira sign-in has no flow yet — the row shows the
    /// shape of the list so future providers slot in naturally.
    private var jiraRow: some View {
        Button {} label: {
            providerPillLabel(
                image: Image(systemName: "diamond.fill"),
                title: "Jira",
                caption: "Coming soon"
            )
        }
        .buttonStyle(.plain)
        .disabled(true)
        .accessibilityIdentifier("oauth.jira")
    }

    /// GitHub sign-in: the Device Flow sheet (mrakofff/gitlab-mobile#14),
    /// with the PAT path as its in-sheet fallback.
    private var githubButton: some View {
        Button {
            showsGitHubDeviceFlow = true
        } label: {
            providerPillLabel(
                image: Image("GitHubMark"),
                title: "GitHub",
                caption: GitHubDeviceFlowRuntimeConfiguration
                    .githubComClientID() == nil
                    ? "Needs a GitHub App"
                    : "Web sign-in"
            )
        }
        .buttonStyle(.plain)
        .disabled(model.isSubmitting)
        .accessibilityIdentifier("oauth.github")
    }

    private var otherWaysDisclosure: some View {
        DisclosureGroup {
            VStack(spacing: 2) {
                selfManagedButton
            }
            .padding(.top, 6)
        } label: {
            Label("Other ways to sign in", systemImage: "ellipsis.circle")
                .font(.appSubheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .tint(.secondary)
        .accessibilityIdentifier("oauth.otherWays")
    }

    private var gitLabDotComButton: some View {
        Button {
            if model.isGitLabDotComConfigured {
                showsGitLabWebSignIn = true
            } else {
                // An unconfigured build can't start web sign-in right
                // away — the setup sheet accepts an Application ID by
                // hand first (the universal GitLab flow).
                showsSelfManagedSignIn = true
            }
        } label: {
            providerPillLabel(
                image: Image("GitLabLogo"),
                title: "GitLab",
                caption: model.isGitLabDotComConfigured
                    ? "Web sign-in"
                    : "Web sign-in · asks for an app ID"
            )
        }
        .buttonStyle(.plain)
        .disabled(model.isSubmitting)
        .accessibilityIdentifier("oauth.submit")
    }

    private var selfManagedButton: some View {
        Button {
            model.usesCustomInstance = true
            showsSelfManagedSignIn = true
        } label: {
            Label("Self-managed GitLab", systemImage: "building.2.fill")
                .font(.appSubheadline)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(model.isSubmitting)
        .accessibilityIdentifier("oauth.selfManaged")
    }

    private var privacyAndSecurityButton: some View {
        Button {
            showsPrivacyAndAccess = true
        } label: {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: "lock.shield.fill")
                    .font(.appBody.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 3) {
                    Text(gitLabDotComActionDetail)
                        .font(.appFootnote)
                        .foregroundStyle(.secondary)

                    Text("Privacy & API access")
                        .font(.appFootnote.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .multilineTextAlignment(.leading)

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.appCaption.bold())
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(model.isSubmitting)
        .accessibilityIdentifier("oauth.privacyAndAccess")
    }

    private var signInFooter: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("Made with ❤️ by \(GitLabAppBranding.repositoryOwner) · v\(appVersion)")
                    .font(.appCaption)
                    .foregroundStyle(.secondary)

                Button {
                    showsRepositoryPage = RepositoryPage(
                        url: repositoryURL
                    )
                } label: {
                    Image("GitHubMark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                }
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
    }

    @ViewBuilder
    private func providerPillLabel(
        image: Image,
        title: String,
        caption: String,
        showsProgress: Bool = false
    ) -> some View {
        HStack(spacing: 12) {
            if showsProgress {
                ProgressView()
                    .frame(width: 24, height: 24)
            } else {
                image
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.appSubheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(caption)
                    .font(.appCaption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.appCaption2.bold())
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(.rect)
    }

    private var appVersion: String {
        Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "1.0"
    }

    private var repositoryURL: URL {
        GitLabAppBranding.repositoryURL
    }

    private var gitLabDotComActionDetail: String {
        if model.isGitLabDotComConfigured {
            return "Passwords, 2FA, and SSO stay with GitLab."
        }

        return "GitLab.com web sign-in is not configured in this build."
    }

    private func authenticationNotice(
        _ message: String
    ) -> some View {
        GitLabOAuthCallout(
            message: message,
            systemImage:
                "person.crop.circle.badge.exclamationmark",
            color: .orange
        )
        .accessibilityIdentifier("oauth.sessionNotice")
    }

    private func failureCallout(
        _ failure: GitLabOAuthSignInFailure
    ) -> some View {
        GitLabOAuthCallout(
            message: failure.description,
            systemImage: "exclamationmark.triangle.fill",
            color: .red
        )
        .accessibilityIdentifier("oauth.error")
    }
}

private struct RepositoryPage: Identifiable {
    let url: URL

    var id: URL { url }
}

/// Sheet identity carries the provider so the token sign-in scene
/// always mounts with the provider the user tapped — a plain
/// `isPresented` sheet captures stale state instead.
private struct TokenSignInSheet: Identifiable {
    let provider: PatSignInProvider

    var id: PatSignInProvider { provider }
}

private struct SelfManagedGitLabOAuthView: View {
    private enum Field: Hashable {
        case instanceURL
        case applicationID
    }

    @Bindable var model: GitLabOAuthSignInModel

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?
    @State private var signInTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    introduction
                    configuration

                    if let failure = model.failure {
                        GitLabOAuthCallout(
                            message: failure.description,
                            systemImage:
                                "exclamationmark.triangle.fill",
                            color: .red
                        )
                        .accessibilityIdentifier("oauth.error")
                    }

                    signInButton
                    setupHelp
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 36)
            }
            .background(Color.appCanvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Self-managed GitLab")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        cancelSignIn()
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            model.usesCustomInstance = true
        }
        .onDisappear {
            cancelSignIn()
        }
    }

    private var introduction: some View {
        HStack(alignment: .top, spacing: 16) {
            Image("GitLabLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)

            Text(
                "Use your instance’s normal web sign-in. Passwords, "
                    + "2FA, and SSO never enter \(GitLabAppBranding.appName)."
            )
            .font(.appSubheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var configuration: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("GitLab instance", systemImage: "server.rack")
                .font(.appHeadline)

            VStack(alignment: .leading, spacing: 8) {
                Text("Instance URL")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(.secondary)

                TextField(
                    "gitlab.example.com",
                    text: $model.customInstanceURL
                )
                .focused($focusedField, equals: .instanceURL)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .onSubmit {
                    focusedField = .applicationID
                }
                .accessibilityLabel("Self-managed GitLab URL")
                .accessibilityIdentifier("oauth.instanceURL")
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("OAuth Application ID")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(.secondary)

                TextField(
                    "Application ID",
                    text: $model.customApplicationID
                )
                .focused($focusedField, equals: .applicationID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit {
                    submitIfPossible()
                }
                .accessibilityIdentifier("oauth.applicationID")

                Text(
                    "A public identifier from your GitLab "
                        + "administrator—not a secret or API key."
                )
                .font(.appFootnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.appRaisedSurface,
            in: .rect(cornerRadius: 20)
        )
    }

    private var signInButton: some View {
        Button {
            startSignIn()
        } label: {
            HStack(spacing: 9) {
                if model.isSubmitting {
                    ProgressView()
                } else {
                    Image(systemName: "safari.fill")
                }

                Text(
                    model.isSubmitting
                        ? "Opening GitLab…"
                        : "Continue in GitLab"
                )
            }
            .font(.appHeadline)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 30)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .tint(Color.accentColor)
        .disabled(!model.canSubmit)
        .accessibilityIdentifier("oauth.selfManagedSubmit")
    }

    private var setupHelp: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                Text(
                    "Register \(GitLabAppBranding.appName) as a public, "
                        + "non-confidential OAuth application with the api scope."
                )

                LabeledContent {
                    Button {
                        UIPasteboard.general.string = model.redirectURI
                    } label: {
                        Label(
                            "Copy",
                            systemImage: "doc.on.doc"
                        )
                        .font(.caption.weight(.semibold))
                        .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Copy redirect URI")
                    .accessibilityIdentifier("oauth.copyRedirectURI")
                } label: {
                    Text(model.redirectURI)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }

                Text(
                    "An administrator can register one shared application "
                        + "for everyone on a self-managed instance."
                )
                .foregroundStyle(.secondary)

                if let setupURL = model.applicationSetupURL {
                    Link(destination: setupURL) {
                        Label(
                            "Open GitLab OAuth applications",
                            systemImage: "arrow.up.right"
                        )
                        .font(.appCallout.weight(.semibold))
                    }
                }
            }
            .font(.appCallout)
            .padding(.top, 12)
        } label: {
            Label(
                "Self-managed setup",
                systemImage: "questionmark.circle"
            )
            .font(.appHeadline)
        }
        .padding(.horizontal, 2)
        .accessibilityIdentifier("oauth.setupHelp")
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

private struct GitLabOAuthCallout: View {
    let message: String
    let systemImage: String
    let color: Color

    var body: some View {
        Label {
            Text(message)
                .font(.appCallout)
                .fixedSize(
                    horizontal: false,
                    vertical: true
                )
        } icon: {
            Image(systemName: systemImage)
        }
        .foregroundStyle(color)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            color.opacity(0.1),
            in: .rect(cornerRadius: 16)
        )
    }
}

#Preview {
    GitLabOAuthSignInScene(
        appSession: AppSession(
            credentialStore: InMemoryGitLabCredentialStore()
        )
    )
}
