import Foundation
import Observation

nonisolated enum BitbucketSignInFailure:
    Equatable,
    Sendable,
    CustomStringConvertible
{
    case authentication(BitbucketSignInError)
    case storage(GitLabCredentialStoreError)

    var description: String {
        switch self {
        case let .authentication(error):
            error.description
        case let .storage(error):
            error.description
        }
    }
}

@MainActor
@Observable
final class BitbucketSignInModel {
    /// Atlassian account → Security → "Create API token with scopes".
    static let tokenSetupURL = URL(
        string: "https://id.atlassian.com/manage-profile/security/api-tokens"
    )!

    var token = "" {
        didSet {
            if oldValue != token {
                failure = nil
            }
        }
    }

    private(set) var isSubmitting = false
    private(set) var failure: BitbucketSignInFailure?

    var canSubmit: Bool {
        !isSubmitting
            && !token.trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
    }

    private let authenticator: any BitbucketPersonalAccessTokenAuthenticating
    private let appSession: AppSession

    init(
        authenticator: any BitbucketPersonalAccessTokenAuthenticating,
        appSession: AppSession
    ) {
        self.authenticator = authenticator
        self.appSession = appSession
    }

    func signIn() async {
        guard !isSubmitting else {
            return
        }

        failure = nil
        isSubmitting = true
        defer {
            isSubmitting = false
        }

        let session: BitbucketStoredSession
        do {
            session = try await authenticator.authenticate(token: token)
        } catch {
            guard !Task.isCancelled else {
                return
            }
            failure = .authentication(error)
            return
        }

        guard !Task.isCancelled else {
            return
        }

        let storedSession: GitLabStoredSession
        do {
            storedSession = try session.gitLabStoredSession()
        } catch {
            failure = .storage(.corruptData)
            return
        }

        do {
            try await appSession.establish(storedSession)
        } catch {
            failure = .storage(error)
            return
        }

        token = ""
    }
}
