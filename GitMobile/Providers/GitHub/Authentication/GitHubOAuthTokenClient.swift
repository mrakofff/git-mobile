import Foundation

/// Exchanges and refreshes GitHub App user access tokens through the
/// OAuth token endpoint (`POST {site}/login/oauth/access_token`).
/// Speaks the shared token-exchanging contract so the GitLab refresh
/// coordinator is reused untouched — GitHub rides the GitLab
/// credential/session envelope in the SPIKE. The authorization-code
/// grant (the web sign-in) additionally needs the GitHub App's client
/// secret, which the refresh grant never requires.
nonisolated struct GitHubOAuthTokenClient<Transport>:
    GitLabOAuthTokenExchanging,
    Sendable
where Transport: GitLabHTTPTransport {
    private let transport: Transport
    private let clientSecret: String?

    /// The client secret is read from the build's runtime
    /// configuration at the sign-in composition site; the refresh
    /// coordinator constructs the client without one.
    init(
        transport: Transport,
        clientSecret: String? = nil
    ) {
        self.transport = transport
        self.clientSecret = clientSecret
    }

    @concurrent
    func exchangeAuthorizationCode(
        configuration: GitLabOAuthConfiguration,
        code: String,
        codeVerifier: String
    ) async throws(GitLabOAuthTokenError) -> GitLabCredential {
        // The web flow needs the secret; without it the sign-in is
        // set up wrong (the composition falls back to Device Flow).
        guard let clientSecret, !clientSecret.isEmpty else {
            throw .invalidRequest
        }

        let gitHubConfiguration: GitHubOAuthConfiguration
        do {
            gitHubConfiguration = try GitHubOAuthConfiguration(
                clientID: configuration.applicationID,
                clientSecret: clientSecret
            )
        } catch {
            throw .configuration(.missingApplicationID)
        }

        let request: URLRequest
        do {
            request = try gitHubConfiguration.authorizationCodeTokenRequest(
                code: code,
                codeVerifier: codeVerifier
            )
        } catch {
            throw .configuration(.invalidURL)
        }

        return try await exchangedCredential(for: request)
    }

    /// Runs one token-endpoint request and reads the expiring-token
    /// contract from the body — the strict variant used by the web
    /// sign-in, where a session without rotating refresh tokens is
    /// not accepted.
    private func exchangedCredential(
        for request: URLRequest
    ) async throws(GitLabOAuthTokenError) -> GitLabCredential {
        guard !Task.isCancelled else {
            throw .cancelled
        }

        let data: Data
        let response: URLResponse

        do {
            (data, response) = try await transport.data(for: request)
        } catch is CancellationError {
            throw .cancelled
        } catch let error as URLError {
            if error.code == .cancelled {
                throw .cancelled
            }
            throw .connectivity(error.code)
        } catch {
            throw .transport
        }

        guard !Task.isCancelled else {
            throw .cancelled
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw .unsupportedResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw Self.endpointError(
                statusCode: httpResponse.statusCode,
                data: data
            )
        }

        let responseBody: GitHubOAuthRefreshResponse

        do {
            responseBody = try JSONDecoder().decode(
                GitHubOAuthRefreshResponse.self,
                from: data
            )
        } catch {
            throw .unsupportedResponse
        }

        guard
            let expiresAt = responseBody.expiresAt(),
            !responseBody.refreshToken
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
        else {
            throw .unsupportedResponse
        }

        do {
            return try GitLabCredential.oauth(
                accessToken: responseBody.accessToken,
                refreshToken: responseBody.refreshToken,
                expiresAt: expiresAt
            )
        } catch {
            throw .unsupportedResponse
        }
    }

    @concurrent
    func refresh(
        configuration: GitLabOAuthConfiguration,
        refreshToken: String
    ) async throws(GitLabOAuthTokenError) -> GitLabCredential {
        // The coordinator derives the configuration from the session's
        // site URL and stored OAuth application ID (the GitHub App's
        // Client ID). Only those travel here — the request itself uses
        // GitHub's own endpoint and fields, not GitLab's.
        let gitHubConfiguration: GitHubDeviceFlowConfiguration
        do {
            gitHubConfiguration = try GitHubDeviceFlowConfiguration(
                host: try GitHubHost(
                    configuration.host.siteURL.absoluteString
                ),
                clientID: configuration.applicationID
            )
        } catch {
            throw .configuration(.invalidHost(.invalidURL))
        }

        let request: URLRequest
        do {
            request = try gitHubConfiguration.refreshTokenRequest(
                refreshToken: refreshToken
            )
        } catch {
            throw .configuration(.invalidURL)
        }

        guard !Task.isCancelled else {
            throw .cancelled
        }

        let data: Data
        let response: URLResponse

        do {
            (data, response) = try await transport.data(for: request)
        } catch is CancellationError {
            throw .cancelled
        } catch let error as URLError {
            if error.code == .cancelled {
                throw .cancelled
            }
            throw .connectivity(error.code)
        } catch {
            throw .transport
        }

        guard !Task.isCancelled else {
            throw .cancelled
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw .unsupportedResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw Self.endpointError(
                statusCode: httpResponse.statusCode,
                data: data
            )
        }

        let responseBody: GitHubOAuthRefreshResponse

        do {
            responseBody = try JSONDecoder().decode(
                GitHubOAuthRefreshResponse.self,
                from: data
            )
        } catch {
            throw .unsupportedResponse
        }

        guard
            let expiresAt = responseBody.expiresAt(),
            !responseBody.refreshToken
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
        else {
            throw .unsupportedResponse
        }

        do {
            return try GitLabCredential.oauth(
                accessToken: responseBody.accessToken,
                refreshToken: responseBody.refreshToken,
                expiresAt: expiresAt
            )
        } catch {
            throw .unsupportedResponse
        }
    }

    private static func endpointError(
        statusCode: Int,
        data: Data
    ) -> GitLabOAuthTokenError {
        // GitHub answers OAuth failures with a JSON `error` body
        // (`invalid_grant`, `bad_refresh_token`, …).
        if
            let oauthError = try? JSONDecoder().decode(
                GitHubOAuthEndpointError.self,
                from: data
            )
        {
            switch oauthError.error {
            case "invalid_grant", "bad_refresh_token", "access_denied":
                return .invalidGrant
            case "incorrect_client_credentials", "device_flow_expired":
                return .invalidApplication
            case "unauthorized_client":
                return .applicationUnavailable
            default:
                break
            }
        }

        switch statusCode {
        case 500...599:
            return .server(statusCode: statusCode)
        default:
            return .http(statusCode: statusCode)
        }
    }
}

private nonisolated struct GitHubOAuthEndpointError: Decodable, Sendable {
    let error: String
}

/// Success body of the refresh grant. Unlike GitLab there is no
/// `created_at`: the clock starts when the response arrives.
private nonisolated struct GitHubOAuthRefreshResponse: Decodable, Sendable {
    let accessToken: String
    let expiresIn: Int?
    let refreshToken: String

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
    }

    /// `expires_in` in seconds from now; absent only on GitHub hosts
    /// that ignore the expiring-token contract.
    func expiresAt() -> Date? {
        guard let expiresIn, expiresIn > 0 else {
            return nil
        }
        return Date().addingTimeInterval(TimeInterval(expiresIn))
    }
}
