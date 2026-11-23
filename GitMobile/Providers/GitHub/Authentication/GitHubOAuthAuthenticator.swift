import Foundation

nonisolated enum GitHubOAuthSignInError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible
{
    case configuration(GitHubOAuthConfigurationError)
    case pkce(GitLabOAuthPKCEError)
    case web(GitLabOAuthWebAuthenticationError)
    /// The shared wrapper's cancellation copy names GitLab; GitHub
    /// gets its own wording.
    case cancelled

    case callback(GitHubOAuthCallbackError)
    case token(GitLabOAuthTokenError)
    case invalidToken
    case forbidden
    case unsupportedResponse
    case api(GitHubRESTClientError)

    var description: String {
        switch self {
        case let .configuration(error):
            error.description
        case let .pkce(error):
            error.description
        case let .web(error):
            error.description
        case .cancelled:
            "GitHub sign-in was cancelled."
        case let .callback(error):
            error.description
        case let .token(error):
            error.description
        case .invalidToken:
            "GitHub rejected the new OAuth token. Start sign-in again."
        case .forbidden:
            "The OAuth token cannot read your GitHub account."
        case .unsupportedResponse:
            "GitHub returned an authentication response that \(AppBranding.appName) could not read."
        case let .api(error):
            error.description
        }
    }

    var errorDescription: String? {
        description
    }
}

/// Runs the GitHub App web sign-in end to end: builds PKCE, opens
/// GitHub's authorize page through the shared `ASWebAuthenticationSession`
/// wrapper, parses the redirect, swaps the code for an expiring user
/// access token, then validates the token with a `GET /user` and stores
/// the session in the GitLab credential envelope the app already speaks.
/// A GitHub App takes no scope parameter — permissions are fixed at
/// registration time.
nonisolated struct GitHubOAuthAuthenticator<
    RandomBytesProvider,
    TokenExchanger,
    Transport,
    WebAuthenticator
>: Sendable
where
    RandomBytesProvider: GitLabOAuthRandomBytesProviding,
    TokenExchanger: GitLabOAuthTokenExchanging,
    Transport: GitLabHTTPTransport,
    WebAuthenticator: GitLabOAuthWebAuthenticating
{
    private let pkceGenerator: GitLabOAuthPKCEGenerator<RandomBytesProvider>
    private let tokenExchanger: TokenExchanger
    private let transport: Transport
    private let webAuthenticator: WebAuthenticator

    init(
        pkceGenerator: GitLabOAuthPKCEGenerator<RandomBytesProvider>,
        tokenExchanger: TokenExchanger,
        transport: Transport,
        webAuthenticator: WebAuthenticator
    ) {
        self.pkceGenerator = pkceGenerator
        self.tokenExchanger = tokenExchanger
        self.transport = transport
        self.webAuthenticator = webAuthenticator
    }

    func authenticate(
        configuration: GitHubOAuthConfiguration
    ) async throws(GitHubOAuthSignInError) -> GitLabStoredSession {
        let pkce: GitLabOAuthPKCE

        do {
            pkce = try pkceGenerator.generate()
        } catch {
            throw .pkce(error)
        }

        let authorizationURL: URL

        do {
            authorizationURL = try configuration.authorizationURL(pkce: pkce)
        } catch {
            throw .configuration(error)
        }

        let callbackURL: URL

        do {
            callbackURL = try await webAuthenticator.authenticate(
                at: authorizationURL,
                callbackURLScheme: GitHubOAuthConfiguration.callbackScheme
            )
        } catch GitLabOAuthWebAuthenticationError.cancelled {
            throw .cancelled
        } catch {
            throw .web(error)
        }

        let authorizationCode: String

        do {
            authorizationCode = try configuration.authorizationCode(
                from: callbackURL,
                expectedState: pkce.state
            )
        } catch {
            throw .callback(error)
        }

        let credential: GitLabCredential

        do {
            credential = try await tokenExchanger.exchangeAuthorizationCode(
                configuration: Self.exchangeConfiguration(for: configuration),
                code: authorizationCode,
                codeVerifier: pkce.codeVerifier
            )
        } catch {
            throw .token(error)
        }

        let authorization: GitHubAuthorization

        switch credential.authorization {
        case let .oauth(accessToken):
            authorization = .oauth(accessToken)
        case let .personalAccessToken(token):
            authorization = .personalAccessToken(token)
        }

        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: authorization,
            transport: transport
        )
        let user: GitHubUserSummary

        do {
            user = try await client.send(
                GitHubRESTRequest<GitHubUserSummary>.json(path: "user")
            )
        } catch GitHubRESTClientError.unauthenticated {
            throw .invalidToken
        } catch GitHubRESTClientError.forbidden {
            throw .forbidden
        } catch let error as GitHubRESTClientError {
            throw .api(error)
        } catch {
            throw .unsupportedResponse
        }

        let gitLabHost: GitLabHost

        do {
            gitLabHost = try GitLabHost(GitHubHost.cloud.siteURL.absoluteString)
        } catch {
            throw .unsupportedResponse
        }

        do {
            return try GitLabStoredSession(
                host: gitLabHost,
                user: GitLabUserSummary(
                    id: user.id,
                    username: user.login,
                    name: user.displayName,
                    avatarURL: user.avatarURL
                ),
                providerID: GitHubProvider.manifest.id,
                oauthApplicationID: configuration.clientID,
                personalAccessTokenMetadata: nil,
                credential: credential
            )
        } catch {
            throw .unsupportedResponse
        }
    }

    /// The token exchanger speaks the shared GitLab-shaped
    /// configuration; the application ID carries the GitHub Client ID
    /// and the site URL selects the endpoint, which is what the
    /// refresh path already does for this secret-riding client. The
    /// GitHub site URL is a fixed, previously validated constant.
    private static func exchangeConfiguration(
        for configuration: GitHubOAuthConfiguration
    ) -> GitLabOAuthConfiguration {
        try! GitLabOAuthConfiguration(
            instanceURL: GitHubHost.cloud.siteURL.absoluteString,
            applicationID: configuration.clientID
        )
    }
}
