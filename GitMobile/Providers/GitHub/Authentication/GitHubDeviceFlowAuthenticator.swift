import Foundation

nonisolated enum GitHubDeviceFlowSignInError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible
{
    case userCancelled
    case denied
    case expired
    case invalidUser(GitHubSignInError)

    var description: String {
        switch self {
        case .userCancelled:
            "GitHub sign-in was cancelled."
        case .denied:
            "GitHub sign-in was denied."
        case .expired:
            "The GitHub sign-in code expired. Start again to get a new one."
        case let .invalidUser(error):
            error.description
        }
    }

    var errorDescription: String? {
        description
    }
}

nonisolated protocol GitHubDeviceFlowAuthenticating: Sendable {
    /// Runs one device-flow session: requests the codes, then polls
    /// until the token arrives, the user denies, or the code expires.
    /// The `await` returns only after the terminal outcome — the
    /// caller observes progress through the session's own state.
    func authenticate(
        host: GitHubHost,
        clientID: String,
        codes: GitHubDeviceFlowSession
    ) async throws(GitHubDeviceFlowSignInError) -> GitLabStoredSession
}

/// Polls the device grant to completion on top of
/// `GitHubDeviceFlowOperating`, then validates the token with a
/// `GET /user` and wraps the result in the GitLab session envelope
/// the credential store speaks.
nonisolated struct GitHubDeviceFlowAuthenticator<
    DeviceFlow: GitHubDeviceFlowOperating,
    Transport
>: GitHubDeviceFlowAuthenticating, Sendable
where Transport: GitLabHTTPTransport {
    private let deviceFlow: DeviceFlow
    private let transport: Transport

    init(
        deviceFlow: DeviceFlow,
        transport: Transport
    ) {
        self.deviceFlow = deviceFlow
        self.transport = transport
    }

    @concurrent
    func authenticate(
        host: GitHubHost,
        clientID: String,
        codes: GitHubDeviceFlowSession
    ) async throws(GitHubDeviceFlowSignInError) -> GitLabStoredSession {
        var interval = codes.minimumPollingInterval

        while Date() < codes.expiresAt {
            let outcome: GitHubDeviceFlowPollOutcome
            do {
                outcome = try await deviceFlow.poll(
                    host: host,
                    clientID: clientID,
                    deviceCode: codes.deviceCode
                )
            } catch {
                throw Self.signinFailure(error)
            }

            switch outcome {
            case .pending:
                // The first poll fires immediately; the interval sits
                // between polls, and cancellation surfaces here.
                try await pause(interval: interval)
                continue
            case let .slowDown(minimumInterval):
                // RFC 8628: add five seconds rather than reset.
                interval = max(interval, TimeInterval(minimumInterval)) + 5
            case .denied:
                throw .denied
            case .expired:
                throw .expired
            case let .token(credential):
                return try await self.session(
                    host: host,
                    clientID: clientID,
                    credential: credential
                )
            }
        }

        throw .expired
    }

    private func pause(interval: TimeInterval) async throws(GitHubDeviceFlowSignInError) {
        do {
            try await Task.sleep(for: .seconds(interval))
        } catch {
            throw .userCancelled
        }
    }

    private func session(
        host: GitHubHost,
        clientID: String,
        credential: GitLabCredential
    ) async throws(GitHubDeviceFlowSignInError) -> GitLabStoredSession {
        // The GitHub client speaks its own authorization enum — the
        // session-layer credential kind maps onto it one to one.
        let githubAuthorization: GitHubAuthorization
        switch credential.authorization {
        case let .oauth(accessToken):
            githubAuthorization = .oauth(accessToken)
        case let .personalAccessToken(token):
            githubAuthorization = .personalAccessToken(token)
        }

        let client = GitHubRESTClient(
            host: host,
            authorization: githubAuthorization,
            transport: transport
        )

        let user: GitHubUserSummary
        do {
            user = try await client.send(
                GitHubRESTRequest<GitHubUserSummary>.json(path: "user")
            )
        } catch GitHubRESTClientError.unauthenticated {
            throw .invalidUser(.invalidToken)
        } catch GitHubRESTClientError.forbidden {
            throw .invalidUser(.forbidden)
        } catch {
            throw .invalidUser(.unsupportedResponse)
        }

        let gitLabHost: GitLabHost
        do {
            gitLabHost = try GitLabHost(host.siteURL.absoluteString)
        } catch {
            throw .invalidUser(.unsupportedResponse)
        }
        let summary = GitLabUserSummary(
            id: user.id,
            username: user.login,
            name: user.displayName,
            avatarURL: user.avatarURL
        )

        do {
            return try GitLabStoredSession(
                host: gitLabHost,
                user: summary,
                providerID: GitHubProvider.manifest.id,
                oauthApplicationID: clientID,
                personalAccessTokenMetadata: nil,
                credential: credential
            )
        } catch {
            throw .invalidUser(.unsupportedResponse)
        }
    }

    private static func signinFailure(
        _ error: GitHubDeviceFlowError
    ) -> GitHubDeviceFlowSignInError {
        switch error {
        case .cancelled:
            .userCancelled
        case .server:
            .invalidUser(.unsupportedResponse)
        case .connectivity:
            .expired
        default:
            .invalidUser(.unsupportedResponse)
        }
    }
}
