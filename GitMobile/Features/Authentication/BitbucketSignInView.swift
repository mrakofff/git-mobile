import SwiftUI

struct BitbucketSignInScene: View {
    @State private var model: BitbucketSignInModel

    init(appSession: AppSession) {
        _model = State(
            initialValue: BitbucketSignInModel(
                authenticator: BitbucketPersonalAccessTokenAuthenticator(
                    transport: URLSessionGitLabHTTPTransport()
                ),
                appSession: appSession
            )
        )
    }

    var body: some View {
        BitbucketSignInView(model: model)
    }
}

struct BitbucketSignInView: View {
    @Bindable var model: BitbucketSignInModel

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTokenFocused: Bool
    @State private var signInTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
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
            .navigationTitle("Bitbucket")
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
        .onDisappear {
            cancelSignIn()
        }
    }

    private var tokenCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("API token", systemImage: "key.fill")
                .font(.appHeadline)

            SecureField("Bitbucket API token", text: $model.token)
                .focused($isTokenFocused)
                .textContentType(.password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .privacySensitive()
                .onSubmit {
                    submitIfPossible()
                }
                .accessibilityIdentifier("bitbucket.token")

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Create the token with these scopes:")
                    .font(.appFootnote)
                    .foregroundStyle(.secondary)

                ForEach(
                    BitbucketSignInError.requiredScopes,
                    id: \.self
                ) { scope in
                    Text(scope)
                        .font(.callout.monospaced().weight(.semibold))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("bitbucket.scopes")

            Link(destination: BitbucketSignInModel.tokenSetupURL) {
                Label(
                    "Create an API token",
                    systemImage: "arrow.up.right"
                )
                .font(.appCallout.weight(.semibold))
            }
            .accessibilityIdentifier("bitbucket.createToken")
        }
        .signInCard()
    }

    private func failureCallout(
        _ failure: BitbucketSignInFailure
    ) -> some View {
        Label {
            Text(failure.description)
                .font(.appCallout)
                .fixedSize(horizontal: false, vertical: true)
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
        .accessibilityIdentifier("bitbucket.error")
    }

    private var signInButton: some View {
        Button {
            startSignIn()
        } label: {
            ZStack {
                Text("Connect Bitbucket")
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
            model.isSubmitting ? "Connecting" : "Connect Bitbucket"
        )
        .accessibilityIdentifier("bitbucket.submit")
    }

    private func submitIfPossible() {
        guard model.canSubmit else {
            return
        }

        startSignIn()
    }

    private func startSignIn() {
        isTokenFocused = false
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
