import Foundation

nonisolated enum GitHubOAuthConfigurationError:
    Error,
    Equatable,
    Sendable,
    CustomStringConvertible
{
    case missingClientID
    case missingClientSecret
    case invalidURL

    var description: String {
        switch self {
        case .missingClientID:
            "Enter the GitHub OAuth Client ID."
        case .missingClientSecret:
            "This build has no GitHub App client secret for web sign-in."
        case .invalidURL:
            "\(AppBranding.appName) could not build the GitHub sign-in URL."
        }
    }
}

nonisolated enum GitHubOAuthCallbackError:
    Error,
    Equatable,
    Sendable,
    CustomStringConvertible
{
    case invalidCallback
    case stateMismatch
    case accessDenied
    case authorizationFailed

    var description: String {
        switch self {
        case .invalidCallback:
            "GitHub returned an invalid OAuth callback."
        case .stateMismatch:
            "\(AppBranding.appName) rejected the GitHub callback because its security state did not match."
        case .accessDenied:
            "GitHub sign-in was denied."
        case .authorizationFailed:
            "GitHub could not authorize \(AppBranding.appName)."
        }
    }
}

/// Builds the GitHub App web sign-in requests — the Authorization Code
/// flow with PKCE against github.com. The Client ID is public; the
/// client secret travels only into the token exchange and lives in the
/// git-ignored `Secrets.xcconfig`. A GitHub App takes no `scope`
/// parameter: permissions are fixed when the App is registered.
nonisolated struct GitHubOAuthConfiguration: Equatable, Sendable {
    /// The same registered callback as the GitLab flow: one URL scheme
    /// in the app bundle carries every provider's OAuth redirect.
    static let callbackScheme = GitLabOAuthConfiguration.callbackScheme
    static let redirectURIString = GitLabOAuthConfiguration.redirectURIString

    let clientID: String
    let clientSecret: String

    init(
        clientID: String,
        clientSecret: String
    ) throws(GitHubOAuthConfigurationError) {
        let normalizedClientID = clientID.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !normalizedClientID.isEmpty else {
            throw .missingClientID
        }
        let normalizedClientSecret = clientSecret.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !normalizedClientSecret.isEmpty else {
            throw .missingClientSecret
        }

        self.clientID = normalizedClientID
        self.clientSecret = normalizedClientSecret
    }

    /// `https://github.com/login/oauth/authorize` — GitHub's own
    /// sign-in page, redirecting back through the app's callback.
    func authorizationURL(
        pkce: GitLabOAuthPKCE
    ) throws(GitHubOAuthConfigurationError) -> URL {
        let components = try siteComponents(path: ["login", "oauth", "authorize"])
        var queryComponents = components
        queryComponents.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(
                name: "redirect_uri",
                value: Self.redirectURIString
            ),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "state", value: pkce.state),
            URLQueryItem(
                name: "code_challenge",
                value: pkce.codeChallenge
            ),
            URLQueryItem(
                name: "code_challenge_method",
                value: "S256"
            ),
            URLQueryItem(name: "allow_signup", value: "false"),
        ]

        guard let url = queryComponents.url else {
            throw .invalidURL
        }
        return url
    }

    /// `POST https://github.com/login/oauth/access_token` — swaps the
    /// authorization code for the user access token. The secret is the
    /// GitHub App's only confidential value and never leaves the app.
    func authorizationCodeTokenRequest(
        code: String,
        codeVerifier: String
    ) throws(GitHubOAuthConfigurationError) -> URLRequest {
        try formRequest(fields: [
            // Exactly the parameter table from the GitHub App user
            // access token docs: client_id, client_secret, code,
            // redirect_uri match, and the PKCE verifier. No
            // `grant_type` — that belongs to the device flow.
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "client_secret", value: clientSecret),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(
                name: "redirect_uri",
                value: Self.redirectURIString
            ),
            URLQueryItem(name: "code_verifier", value: codeVerifier),
        ])
    }

    /// Parses the redirect back into the app: scheme/host/path match,
    /// `state` echo, and GitHub's `error` codes before any `code`.
    func authorizationCode(
        from callbackURL: URL,
        expectedState: String
    ) throws(GitHubOAuthCallbackError) -> String {
        guard
            callbackURL.scheme == Self.callbackScheme,
            callbackURL.host(percentEncoded: false) == "oauth",
            callbackURL.path == "/callback",
            let components = URLComponents(
                url: callbackURL,
                resolvingAgainstBaseURL: false
            )
        else {
            throw .invalidCallback
        }

        let values = Dictionary(
            components.queryItems?.compactMap { item in
                item.value.map { (item.name, $0) }
            } ?? [],
            uniquingKeysWith: { first, _ in first }
        )

        guard values["state"] == expectedState else {
            throw .stateMismatch
        }

        if let error = values["error"] {
            throw Self.callbackError(for: error)
        }

        guard
            let code = values["code"]?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !code.isEmpty
        else {
            throw .invalidCallback
        }
        return code
    }

    private func siteComponents(
        path: [String]
    ) throws(GitHubOAuthConfigurationError) -> URLComponents {
        // The GitHub App authorizes on github.com itself; GitHub
        // Enterprise sign-in goes through the Device Flow instead.
        guard var components = URLComponents(
            url: GitHubHost.cloud.siteURL,
            resolvingAgainstBaseURL: false
        ) else {
            throw .invalidURL
        }

        for component in path {
            components.percentEncodedPath += "/\(component)"
        }
        return components
    }

    private func formRequest(
        fields: [URLQueryItem]
    ) throws(GitHubOAuthConfigurationError) -> URLRequest {
        let tokenComponents = try siteComponents(
            path: ["login", "oauth", "access_token"]
        )
        guard let url = tokenComponents.url else {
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

    private static func callbackError(
        for code: String
    ) -> GitHubOAuthCallbackError {
        // A GitHub App redirects back with `error=access_denied` when
        // the user refuses; anything else is an authorization failure.
        switch code {
        case "access_denied":
            .accessDenied
        default:
            .authorizationFailed
        }
    }
}
