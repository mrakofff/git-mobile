import Foundation
import Testing
@testable import GitMobile

@Suite("GitHub OAuth web sign-in")
@MainActor
struct GitHubOAuthAuthenticatorTests {
    @Test("Completes PKCE, exchanges the code, validates the user, and stores a GitHub session")
    func authenticates() async throws {
        let token = try GitLabCredential.oauth(
            accessToken: "ghu_web",
            refreshToken: "ghr_web",
            expiresAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let webAuthenticator = StubWebAuthenticator(outcome: .code("code-123"))
        let tokenExchanger = StubTokenExchanger(outcome: .success(token))
        let authenticator = makeAuthenticator(
            webAuthenticator: webAuthenticator,
            tokenExchanger: tokenExchanger,
            apiOutcome: .user
        )
        let configuration = try GitHubOAuthConfiguration(
            clientID: "client-id",
            clientSecret: "client-secret"
        )

        let session = try await authenticator.authenticate(
            configuration: configuration
        )

        #expect(session.providerID == GitHubProvider.manifest.id)
        #expect(session.user.username == "octocat")
        #expect(session.oauthApplicationID == "client-id")
        #expect(session.credential == token)
        #expect(session.credentialKind == .oauth)
        #expect(session.canRefreshOAuth)

        let authorizationURL = try #require(webAuthenticator.authorizationURL)
        let components = try #require(
            URLComponents(
                url: authorizationURL,
                resolvingAgainstBaseURL: false
            )
        )
        let query = Dictionary(
            components.queryItems?.compactMap { item in
                item.value.map { (item.name, $0) }
            } ?? [],
            uniquingKeysWith: { first, _ in first }
        )
        #expect(
            authorizationURL.absoluteString.hasPrefix(
                "https://github.com/login/oauth/authorize?"
            )
        )
        #expect(query["client_id"] == "client-id")
        #expect(webAuthenticator.callbackURLScheme == "git-mobile")

        let exchange = try #require(await tokenExchanger.lastExchange)
        #expect(exchange.code == "code-123")
        #expect((43...128).contains(exchange.codeVerifier.count))
    }

    @Test("Rejects denied and state-mismatched callbacks before token exchange")
    func rejectsCallbackFailures() async throws {
        let token = try GitLabCredential.oauth(
            accessToken: "unused",
            refreshToken: "unused",
            expiresAt: nil
        )
        let deniedExchanger = StubTokenExchanger(outcome: .success(token))
        let denied = makeAuthenticator(
            webAuthenticator: StubWebAuthenticator(outcome: .denied),
            tokenExchanger: deniedExchanger,
            apiOutcome: .user
        )
        let mismatchExchanger = StubTokenExchanger(outcome: .success(token))
        let mismatch = makeAuthenticator(
            webAuthenticator: StubWebAuthenticator(outcome: .stateMismatch),
            tokenExchanger: mismatchExchanger,
            apiOutcome: .user
        )
        let configuration = try makeConfiguration()

        await #expect(
            throws: GitHubOAuthSignInError.callback(.accessDenied)
        ) {
            try await denied.authenticate(configuration: configuration)
        }
        await #expect(
            throws: GitHubOAuthSignInError.callback(.stateMismatch)
        ) {
            try await mismatch.authenticate(configuration: configuration)
        }
        #expect(await deniedExchanger.exchangeCount == 0)
        #expect(await mismatchExchanger.exchangeCount == 0)
    }

    @Test("Rejects an OAuth token that cannot validate the current user")
    func rejectsInvalidUserToken() async throws {
        let token = try GitLabCredential.oauth(
            accessToken: "invalid",
            refreshToken: "refresh",
            expiresAt: nil
        )
        let authenticator = makeAuthenticator(
            webAuthenticator: StubWebAuthenticator(outcome: .code("code")),
            tokenExchanger: StubTokenExchanger(outcome: .success(token)),
            apiOutcome: .unauthenticated
        )

        await #expect(throws: GitHubOAuthSignInError.invalidToken) {
            try await authenticator.authenticate(
                configuration: makeConfiguration()
            )
        }
    }
}

private extension GitHubOAuthAuthenticatorTests {
    @MainActor
    final class StubWebAuthenticator: GitLabOAuthWebAuthenticating {
        enum Outcome {
            case code(String)
            case denied
            case stateMismatch
            case cancelled
        }

        let outcome: Outcome
        private(set) var authorizationURL: URL?
        private(set) var callbackURLScheme: String?

        init(outcome: Outcome) {
            self.outcome = outcome
        }

        func authenticate(
            at authorizationURL: URL,
            callbackURLScheme: String
        ) async throws(GitLabOAuthWebAuthenticationError) -> URL {
            self.authorizationURL = authorizationURL
            self.callbackURLScheme = callbackURLScheme

            if case .cancelled = outcome {
                throw .cancelled
            }

            let components = URLComponents(
                url: authorizationURL,
                resolvingAgainstBaseURL: false
            )
            let state = components?.queryItems?
                .first(where: { $0.name == "state" })?
                .value ?? ""

            switch outcome {
            case let .code(code):
                return URL(
                    string:
                        "git-mobile://oauth/callback?code=\(code)&state=\(state)"
                )!
            case .denied:
                return URL(
                    string:
                        "git-mobile://oauth/callback?error=access_denied&state=\(state)"
                )!
            case .stateMismatch:
                return URL(
                    string: "git-mobile://oauth/callback?code=code&state=wrong"
                )!
            case .cancelled:
                throw .cancelled
            }
        }
    }

    actor StubTokenExchanger: GitLabOAuthTokenExchanging {
        struct Exchange: Sendable {
            let code: String
            let codeVerifier: String
        }

        enum Outcome: Sendable {
            case success(GitLabCredential)
            case failure(GitLabOAuthTokenError)
        }

        let outcome: Outcome
        private(set) var exchanges: [Exchange] = []

        var lastExchange: Exchange? {
            exchanges.last
        }

        var exchangeCount: Int {
            exchanges.count
        }

        init(outcome: Outcome) {
            self.outcome = outcome
        }

        func exchangeAuthorizationCode(
            configuration: GitLabOAuthConfiguration,
            code: String,
            codeVerifier: String
        ) async throws(GitLabOAuthTokenError) -> GitLabCredential {
            exchanges.append(
                Exchange(code: code, codeVerifier: codeVerifier)
            )

            switch outcome {
            case let .success(credential):
                return credential
            case let .failure(error):
                throw error
            }
        }

        func refresh(
            configuration: GitLabOAuthConfiguration,
            refreshToken: String
        ) async throws(GitLabOAuthTokenError) -> GitLabCredential {
            throw .invalidGrant
        }
    }

    nonisolated struct FixedRandomBytesProvider:
        GitLabOAuthRandomBytesProviding,
        Sendable
    {
        func randomBytes(
            count: Int
        ) throws(GitLabOAuthPKCEError) -> Data {
            Data((0..<count).map { UInt8($0 % 256) })
        }
    }

    nonisolated enum APIOutcome: Sendable {
        case user
        case unauthenticated
    }

    nonisolated struct StubAPITransport: GitLabHTTPTransport {
        let outcome: APIOutcome

        func data(
            for request: URLRequest
        ) async throws -> (Data, URLResponse) {
            let statusCode: Int
            let data: Data

            switch outcome {
            case .user:
                statusCode = 200
                data = Data(
                    #"{"id":42,"login":"octocat","name":"The Octocat","avatar_url":"https://github.com/octocat.png"}"#
                        .utf8
                )
            case .unauthenticated:
                statusCode = 401
                data = Data()
            }

            return (
                data,
                HTTPURLResponse(
                    url: request.url!,
                    statusCode: statusCode,
                    httpVersion: "HTTP/2",
                    headerFields: nil
                )!
            )
        }
    }

    func makeAuthenticator(
        webAuthenticator: StubWebAuthenticator,
        tokenExchanger: StubTokenExchanger,
        apiOutcome: APIOutcome
    ) -> GitHubOAuthAuthenticator<
        FixedRandomBytesProvider,
        StubTokenExchanger,
        StubAPITransport,
        StubWebAuthenticator
    > {
        GitHubOAuthAuthenticator(
            pkceGenerator: GitLabOAuthPKCEGenerator(
                randomBytesProvider: FixedRandomBytesProvider()
            ),
            tokenExchanger: tokenExchanger,
            transport: StubAPITransport(outcome: apiOutcome),
            webAuthenticator: webAuthenticator
        )
    }

    nonisolated func makeConfiguration() throws -> GitHubOAuthConfiguration {
        try GitHubOAuthConfiguration(
            clientID: "client-id",
            clientSecret: "client-secret"
        )
    }
}
