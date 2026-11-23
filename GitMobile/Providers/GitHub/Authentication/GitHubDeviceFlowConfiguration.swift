import Foundation

nonisolated enum GitHubDeviceFlowConfigurationError:
    Error,
    Equatable,
    Sendable,
    CustomStringConvertible
{
    case missingClientID
    case invalidURL

    var description: String {
        switch self {
        case .missingClientID:
            "Enter the GitHub OAuth Client ID."
        case .invalidURL:
            "\(AppBranding.appName) could not build the GitHub sign-in URL."
        }
    }
}

/// Builds the GitHub Device Flow (RFC 8628) requests against a host's
/// site URL — OAuth endpoints live on the site itself, not on the v3
/// API host. Only a Client ID is needed; GitHub requires no client
/// secret for the device grant.
nonisolated struct GitHubDeviceFlowConfiguration: Equatable, Sendable {
    let host: GitHubHost
    let clientID: String

    init(
        host: GitHubHost,
        clientID: String
    ) throws(GitHubDeviceFlowConfigurationError) {
        let normalizedClientID = clientID.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !normalizedClientID.isEmpty else {
            throw .missingClientID
        }

        self.host = host
        self.clientID = normalizedClientID
    }

    /// Where the user enters the code: `https://github.com/login/device`.
    var verificationURI: URL {
        var components = URLComponents(
            url: host.siteURL,
            resolvingAgainstBaseURL: false
        )
        components?.percentEncodedPath += "/login/device"
        return components?.url ?? host.siteURL
    }

    /// `POST {site}/login/device/code` — asks for device and user codes.
    /// Desktop/browser apps cannot pass `scope` for a GitHub App; the
    /// permissions are fixed at registration time.
    func deviceCodeRequest() throws(GitHubDeviceFlowConfigurationError) -> URLRequest {
        try postForm(
            path: ["login", "device", "code"],
            fields: [
                URLQueryItem(name: "client_id", value: clientID)
            ]
        )
    }

    /// `POST {site}/login/oauth/access_token` — one polling round for
    /// the token. The device grant needs no client secret.
    func tokenPollRequest(
        deviceCode: String
    ) throws(GitHubDeviceFlowConfigurationError) -> URLRequest {
        try postForm(
            path: ["login", "oauth", "access_token"],
            fields: [
                URLQueryItem(name: "client_id", value: clientID),
                URLQueryItem(name: "device_code", value: deviceCode),
                URLQueryItem(
                    name: "grant_type",
                    value: "urn:ietf:params:oauth:grant-type:device_code"
                ),
            ]
        )
    }

    /// `POST {site}/login/oauth/access_token` — rotates an expiring
    /// user access token with its refresh token (GitHub App
    /// "Expiring user tokens"). Rotates the refresh token too.
    func refreshTokenRequest(
        refreshToken: String
    ) throws(GitHubDeviceFlowConfigurationError) -> URLRequest {
        try postForm(
            path: ["login", "oauth", "access_token"],
            fields: [
                URLQueryItem(name: "client_id", value: clientID),
                URLQueryItem(
                    name: "grant_type",
                    value: "refresh_token"
                ),
                URLQueryItem(name: "refresh_token", value: refreshToken),
            ]
        )
    }

    private func postForm(
        path: [String],
        fields: [URLQueryItem]
    ) throws(GitHubDeviceFlowConfigurationError) -> URLRequest {
        guard
            var components = URLComponents(
                url: host.siteURL,
                resolvingAgainstBaseURL: false
            )
        else {
            throw .invalidURL
        }

        for component in path {
            components.percentEncodedPath += "/\(component)"
        }
        guard let url = components.url else {
            throw .invalidURL
        }

        var formComponents = URLComponents()
        formComponents.queryItems = fields
        guard let encodedForm = formComponents.percentEncodedQuery else {
            throw .invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data(encodedForm.utf8)
        // GitHub answers form-encoded unless JSON is accepted explicitly.
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(
            "application/x-www-form-urlencoded",
            forHTTPHeaderField: "Content-Type"
        )
        return request
    }
}
