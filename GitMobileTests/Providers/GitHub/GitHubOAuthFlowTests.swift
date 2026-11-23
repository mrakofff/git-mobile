import Foundation
import Testing
@testable import GitMobile

@Suite("GitHub OAuth web flow construction")
struct GitHubOAuthFlowTests {
    @Test("Builds the GitHub authorize URL without a scope parameter")
    func buildsAuthorizationURL() throws {
        let configuration = try makeConfiguration()
        let pkce = try GitLabOAuthPKCE(
            state: "secure_state",
            codeVerifier: String(repeating: "v", count: 64)
        )

        let authorizationURL = try configuration.authorizationURL(pkce: pkce)
        let components = try #require(
            URLComponents(
                url: authorizationURL,
                resolvingAgainstBaseURL: false
            )
        )
        let query = queryDictionary(components.queryItems)

        #expect(
            components.string?.hasPrefix(
                "https://github.com/login/oauth/authorize?"
            ) == true
        )
        #expect(query["client_id"] == "client-id")
        #expect(
            query["redirect_uri"] == GitLabOAuthConfiguration.redirectURIString
        )
        #expect(query["response_type"] == "code")
        #expect(query["state"] == "secure_state")
        #expect(query["code_challenge"] == pkce.codeChallenge)
        #expect(query["code_challenge_method"] == "S256")
        #expect(query["allow_signup"] == "false")
        #expect(query["scope"] == nil)
    }

    @Test("Builds the token exchange request with the client secret")
    func buildsTokenRequest() throws {
        let configuration = try makeConfiguration()
        let pkce = try GitLabOAuthPKCE(
            state: "state",
            codeVerifier: String(repeating: "x", count: 43)
        )

        let tokenRequest = try configuration.authorizationCodeTokenRequest(
            code: "returned-code",
            codeVerifier: pkce.codeVerifier
        )
        let form = try formDictionary(tokenRequest)

        #expect(
            tokenRequest.url?.absoluteString
                == "https://github.com/login/oauth/access_token"
        )
        #expect(tokenRequest.httpMethod == "POST")
        #expect(
            tokenRequest.value(forHTTPHeaderField: "Accept")
                == "application/json"
        )
        #expect(form["client_id"] == "client-id")
        #expect(form["client_secret"] == "client-secret")
        #expect(form["code"] == "returned-code")
        #expect(form["code_verifier"] == pkce.codeVerifier)
        #expect(form["grant_type"] == nil)
        #expect(
            form["redirect_uri"] == GitLabOAuthConfiguration.redirectURIString
        )
    }

    @Test("Parses successful callbacks and rejects failures")
    func parsesCallbacks() throws {
        let configuration = try makeConfiguration()

        let code = try configuration.authorizationCode(
            from: try #require(
                URL(
                    string:
                        "git-mobile://oauth/callback?code=code-123&state=state-123"
                )
            ),
            expectedState: "state-123"
        )
        #expect(code == "code-123")

        #expect(throws: GitHubOAuthCallbackError.stateMismatch) {
            try configuration.authorizationCode(
                from: try #require(
                    URL(
                        string:
                            "git-mobile://oauth/callback?code=code-123&state=wrong"
                    )
                ),
                expectedState: "state-123"
            )
        }
        #expect(throws: GitHubOAuthCallbackError.accessDenied) {
            try configuration.authorizationCode(
                from: try #require(
                    URL(
                        string:
                            "git-mobile://oauth/callback?error=access_denied&state=state-123"
                    )
                ),
                expectedState: "state-123"
            )
        }
        #expect(throws: GitHubOAuthCallbackError.invalidCallback) {
            try configuration.authorizationCode(
                from: try #require(
                    URL(string: "other://oauth/callback?code=c&state=s")
                ),
                expectedState: "s"
            )
        }
        #expect(throws: GitHubOAuthCallbackError.invalidCallback) {
            try configuration.authorizationCode(
                from: try #require(
                    URL(string: "git-mobile://oauth/callback?state=state-123")
                ),
                expectedState: "state-123"
            )
        }
    }

    @Test("Rejects an incomplete web configuration")
    func rejectsIncompleteConfiguration() {
        #expect(throws: GitHubOAuthConfigurationError.missingClientID) {
            try GitHubOAuthConfiguration(clientID: " ", clientSecret: "secret")
        }
        #expect(throws: GitHubOAuthConfigurationError.missingClientSecret) {
            try GitHubOAuthConfiguration(
                clientID: "client-id",
                clientSecret: "   "
            )
        }
    }

    @Test(
        "The web flow gate needs both the client ID and the client secret",
        arguments: [
            (nil, nil, false),
            ("client-id", nil, false),
            (nil, "client-secret", false),
            ("client-id", "client-secret", true),
        ]
    )
    func gatesWebFlowOnBothValues(
        clientID: String?,
        clientSecret: String?,
        expectedConfiguration: Bool
    ) {
        var informationPropertyList: [String: Any] = [:]

        if let clientID {
            informationPropertyList[GitHubDeviceFlowRuntimeConfiguration
                .informationPropertyListKey] = clientID
        }
        if let clientSecret {
            informationPropertyList[GitHubDeviceFlowRuntimeConfiguration
                .secretInformationPropertyListKey] = clientSecret
        }

        let configuration = GitHubDeviceFlowRuntimeConfiguration
            .githubComWebFlowConfiguration(
                environment: [:],
                informationPropertyList: informationPropertyList
            )

        #expect((configuration != nil) == expectedConfiguration)
        if let configuration {
            #expect(configuration.clientID == clientID)
            #expect(configuration.clientSecret == clientSecret)
        }
    }
}

private extension GitHubOAuthFlowTests {
    nonisolated func makeConfiguration() throws -> GitHubOAuthConfiguration {
        try GitHubOAuthConfiguration(
            clientID: "client-id",
            clientSecret: "client-secret"
        )
    }

    nonisolated func queryDictionary(
        _ queryItems: [URLQueryItem]?
    ) -> [String: String] {
        Dictionary(
            queryItems?.compactMap { item in
                item.value.map { (item.name, $0) }
            } ?? [],
            uniquingKeysWith: { first, _ in first }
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
        return queryDictionary(components.queryItems)
    }
}
