import Foundation
import Testing
@testable import GitMobile

@Suite("GitHub OAuth token client")
struct GitHubOAuthTokenClientTests {
    @Test("Refreshes with GitHub's grant fields and rotates both tokens")
    func refreshesTokens() async throws {
        let transport = RecordingTransport(
            outcomes: [
                .response(
                    validRefreshResponse(
                        accessToken: "ghu_new",
                        refreshToken: "ghr_rotated"
                    ),
                    try makeHTTPResponse(statusCode: 200)
                ),
            ]
        )
        let client = GitHubOAuthTokenClient(transport: transport)

        let credential = try await client.refresh(
            configuration: makeConfiguration(),
            refreshToken: "ghr_original"
        )

        #expect(
            credential
                == (try GitLabCredential.oauth(
                    accessToken: "ghu_new",
                    refreshToken: "ghr_rotated",
                    expiresAt: credential.oauthExpiresAt
                ))
        )
        #expect(credential.canRefreshOAuth)
        #expect(credential.oauthExpiresAt != nil)

        let request = try #require(await transport.requests.first)
        let form = try formDictionary(request)

        #expect(
            request.url?.absoluteString
                == "https://github.com/login/oauth/access_token"
        )
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(form["grant_type"] == "refresh_token")
        #expect(form["refresh_token"] == "ghr_original")
        #expect(form["client_id"] == "client-id")
        #expect(form["client_secret"] == nil)
        #expect(form["redirect_uri"] == nil)
    }

    @Test("Exchanges the authorization code with GitHub's grant fields")
    func exchangesAuthorizationCode() async throws {
        let transport = RecordingTransport(
            outcomes: [
                .response(
                    validRefreshResponse(
                        accessToken: "ghu_web",
                        refreshToken: "ghr_web"
                    ),
                    try makeHTTPResponse(statusCode: 200)
                ),
            ]
        )
        let client = GitHubOAuthTokenClient(
            transport: transport,
            clientSecret: "client-secret"
        )

        let credential = try await client.exchangeAuthorizationCode(
            configuration: makeConfiguration(),
            code: "returned-code",
            codeVerifier: String(repeating: "v", count: 64)
        )

        #expect(
            credential
                == (try GitLabCredential.oauth(
                    accessToken: "ghu_web",
                    refreshToken: "ghr_web",
                    expiresAt: credential.oauthExpiresAt
                ))
        )
        #expect(credential.oauthExpiresAt != nil)

        let request = try #require(await transport.requests.first)
        let form = try formDictionary(request)

        #expect(
            request.url?.absoluteString
                == "https://github.com/login/oauth/access_token"
        )
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(
            request.value(forHTTPHeaderField: "Content-Type")
                == "application/x-www-form-urlencoded"
        )
        #expect(form["client_id"] == "client-id")
        #expect(form["client_secret"] == "client-secret")
        #expect(form["code"] == "returned-code")
        #expect(form["code_verifier"] == String(repeating: "v", count: 64))
        // No `grant_type` — that belongs to the device flow.
        #expect(form["grant_type"] == nil)
        #expect(
            form["redirect_uri"] == GitLabOAuthConfiguration.redirectURIString
        )
    }

    @Test("A missing client secret rejects the exchange before any request")
    func rejectsExchangeWithoutSecret() async throws {
        let transport = RecordingTransport(outcomes: [])
        let client = GitHubOAuthTokenClient(transport: transport)

        await #expect(throws: GitLabOAuthTokenError.invalidRequest) {
            try await client.exchangeAuthorizationCode(
                configuration: makeConfiguration(),
                code: "code",
                codeVerifier: String(repeating: "v", count: 64)
            )
        }
        #expect(await transport.requests.isEmpty)
    }

    @Test("Rejects a web exchange without the expiring-token contract")
    func rejectsExchangeWithoutRefreshToken() async throws {
        let noRefresh = RecordingTransport(
            outcomes: [
                .response(
                    Data(#"{"access_token":"ghu_x","expires_in":28800}"#.utf8),
                    try makeHTTPResponse(statusCode: 200)
                ),
            ]
        )
        await #expect(throws: GitLabOAuthTokenError.unsupportedResponse) {
            try await GitHubOAuthTokenClient(
                transport: noRefresh,
                clientSecret: "client-secret"
            ).exchangeAuthorizationCode(
                configuration: makeConfiguration(),
                code: "code",
                codeVerifier: String(repeating: "v", count: 64)
            )
        }

        let noExpiry = RecordingTransport(
            outcomes: [
                .response(
                    Data(
                        #"{"access_token":"ghu_x","refresh_token":"ghr_y"}"#
                            .utf8
                    ),
                    try makeHTTPResponse(statusCode: 200)
                ),
            ]
        )
        await #expect(throws: GitLabOAuthTokenError.unsupportedResponse) {
            try await GitHubOAuthTokenClient(
                transport: noExpiry,
                clientSecret: "client-secret"
            ).exchangeAuthorizationCode(
                configuration: makeConfiguration(),
                code: "code",
                codeVerifier: String(repeating: "v", count: 64)
            )
        }
    }

    @Test(
        "Maps documented refresh endpoint errors",
        arguments: [
            ("invalid_grant", GitLabOAuthTokenError.invalidGrant),
            ("bad_refresh_token", GitLabOAuthTokenError.invalidGrant),
            (
                "incorrect_client_credentials",
                GitLabOAuthTokenError.invalidApplication
            ),
            (
                "unauthorized_client",
                GitLabOAuthTokenError.applicationUnavailable
            ),
        ]
    )
    func mapsEndpointErrors(
        code: String,
        expectedError: GitLabOAuthTokenError
    ) async throws {
        let transport = RecordingTransport(
            outcomes: [
                .response(
                    Data(#"{"error":"\#(code)","error_description":"redacted"}"#.utf8),
                    try makeHTTPResponse(statusCode: 400)
                ),
            ]
        )
        let client = GitHubOAuthTokenClient(transport: transport)

        await #expect(throws: expectedError) {
            try await client.refresh(
                configuration: makeConfiguration(),
                refreshToken: "ghr_secret"
            )
        }
    }

    @Test("Maps server and non-OAuth HTTP failures")
    func mapsHTTPFailures() async throws {
        let server = RecordingTransport(
            outcomes: [
                .response(
                    Data("boom".utf8),
                    try makeHTTPResponse(statusCode: 503)
                ),
            ]
        )
        await #expect(throws: GitLabOAuthTokenError.server(statusCode: 503)) {
            try await GitHubOAuthTokenClient(transport: server).refresh(
                configuration: makeConfiguration(),
                refreshToken: "ghr_secret"
            )
        }

        let other = RecordingTransport(
            outcomes: [
                .response(
                    Data(#"{"unexpected":"shape"}"#.utf8),
                    try makeHTTPResponse(statusCode: 418)
                ),
            ]
        )
        await #expect(throws: GitLabOAuthTokenError.http(statusCode: 418)) {
            try await GitHubOAuthTokenClient(transport: other).refresh(
                configuration: makeConfiguration(),
                refreshToken: "ghr_secret"
            )
        }
    }

    @Test("Rejects malformed and incomplete refresh responses")
    func rejectsUnsupportedResponses() async throws {
        let malformed = RecordingTransport(
            outcomes: [
                .response(
                    Data(#"{"access_token":"ghu_x"}"#.utf8),
                    try makeHTTPResponse(statusCode: 200)
                ),
            ]
        )
        await #expect(throws: GitLabOAuthTokenError.unsupportedResponse) {
            try await GitHubOAuthTokenClient(transport: malformed).refresh(
                configuration: makeConfiguration(),
                refreshToken: "ghr_secret"
            )
        }

        let noExpiry = RecordingTransport(
            outcomes: [
                .response(
                    Data(
                        #"{"access_token":"ghu_x","refresh_token":"ghr_y"}"#
                            .utf8
                    ),
                    try makeHTTPResponse(statusCode: 200)
                ),
            ]
        )
        await #expect(throws: GitLabOAuthTokenError.unsupportedResponse) {
            try await GitHubOAuthTokenClient(transport: noExpiry).refresh(
                configuration: makeConfiguration(),
                refreshToken: "ghr_secret"
            )
        }
    }
}

private extension GitHubOAuthTokenClientTests {
    actor RecordingTransport: GitLabHTTPTransport {
        nonisolated enum Outcome: Sendable {
            case response(Data, URLResponse)
            case urlError(URLError)
            case cancellation
        }

        private var outcomes: [Outcome]
        private(set) var requests: [URLRequest] = []

        init(outcomes: [Outcome]) {
            self.outcomes = outcomes
        }

        func data(
            for request: URLRequest
        ) async throws -> (Data, URLResponse) {
            requests.append(request)

            guard !outcomes.isEmpty else {
                throw URLError(.unknown)
            }

            let outcome = outcomes.removeFirst()
            switch outcome {
            case let .response(data, response):
                return (data, response)
            case let .urlError(error):
                throw error
            case .cancellation:
                throw CancellationError()
            }
        }
    }

    nonisolated func makeConfiguration() throws -> GitLabOAuthConfiguration {
        try GitLabOAuthConfiguration(
            instanceURL: "https://github.com",
            applicationID: "client-id"
        )
    }

    nonisolated func validRefreshResponse(
        accessToken: String,
        refreshToken: String
    ) -> Data {
        Data(
            """
            {
              "access_token": "\(accessToken)",
              "token_type": "bearer",
              "expires_in": 28800,
              "refresh_token": "\(refreshToken)",
              "refresh_token_expires_in": 15724800,
              "scope": ""
            }
            """.utf8
        )
    }

    nonisolated func makeHTTPResponse(
        statusCode: Int
    ) throws -> HTTPURLResponse {
        let url = try #require(
            URL(string: "https://github.com/login/oauth/access_token")
        )

        return try #require(
            HTTPURLResponse(
                url: url,
                statusCode: statusCode,
                httpVersion: "HTTP/2",
                headerFields: nil
            )
        )
    }

    nonisolated func formDictionary(
        _ request: URLRequest
    ) throws -> [String: String] {
        let body = try #require(request.httpBody)
        let bodyString = try #require(String(data: body, encoding: .utf8))
        let components = try #require(
            URLComponents(string: "https://example.com?\(bodyString)")
        )

        return Dictionary(
            components.queryItems?.compactMap { item in
                item.value.map { (item.name, $0) }
            } ?? [],
            uniquingKeysWith: { first, _ in first }
        )
    }
}
