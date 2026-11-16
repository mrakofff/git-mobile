import Foundation

nonisolated enum GitHubHostError: Error, Equatable, Sendable, CustomStringConvertible {
    case empty
    case invalidURL
    case missingHost
    case unsupportedScheme(String)
    case credentialsNotAllowed
    case queryOrFragmentNotAllowed

    var description: String {
        switch self {
        case .empty:
            "The GitHub host is empty."
        case .invalidURL:
            "The GitHub host is not a valid URL."
        case .missingHost:
            "The GitHub URL does not include a host."
        case let .unsupportedScheme(scheme):
            "GitHub hosts must use HTTPS, not \(scheme)."
        case .credentialsNotAllowed:
            "Credentials cannot be included in a GitHub host URL."
        case .queryOrFragmentNotAllowed:
            "A GitHub host URL cannot include a query or fragment."
        }
    }
}

/// A GitHub (or GitHub Enterprise) host: site URL plus the REST v3 base URL.
nonisolated struct GitHubHost: Codable, Equatable, Sendable {
    static let cloud = (try? GitHubHost("https://github.com"))!

    let siteURL: URL
    let apiBaseURL: URL

    init(_ input: String) throws(GitHubHostError) {
        let trimmedInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInput.isEmpty else {
            throw .empty
        }

        let inputWithScheme = if trimmedInput.contains("://") {
            trimmedInput
        } else {
            "https://\(trimmedInput)"
        }

        guard var components = URLComponents(string: inputWithScheme) else {
            throw .invalidURL
        }

        let scheme = components.scheme?.lowercased() ?? ""
        guard scheme == "https" else {
            throw .unsupportedScheme(scheme)
        }
        guard let host = components.host, !host.isEmpty else {
            throw .missingHost
        }
        guard components.user == nil, components.password == nil else {
            throw .credentialsNotAllowed
        }
        guard components.query == nil, components.fragment == nil else {
            throw .queryOrFragmentNotAllowed
        }

        components.scheme = "https"
        components.percentEncodedPath = Self.normalizedSitePath(
            components.percentEncodedPath
        )
        guard let siteURL = components.url else {
            throw .invalidURL
        }

        // github.com serves the REST v3 API from api.github.com;
        // self-hosted instances serve it under /api/v3.
        let apiBaseURL: URL

        if
            host.lowercased() == "github.com",
            siteURL.path.isEmpty
                || siteURL.path == "/"
        {
            guard
                let cloudAPI = URL(string: "https://api.github.com/")
            else {
                throw .invalidURL
            }
            apiBaseURL = cloudAPI
        } else {
            var apiComponents = components
            apiComponents.percentEncodedPath =
                components.percentEncodedPath + "/api/v3"
            guard
                let selfHostedAPI = apiComponents.url
            else {
                throw .invalidURL
            }
            apiBaseURL = selfHostedAPI
        }

        self.siteURL = siteURL
        self.apiBaseURL = apiBaseURL
    }

    private static func normalizedSitePath(_ path: String) -> String {
        var components = path.split(
            separator: "/",
            omittingEmptySubsequences: true
        )

        if
            components.count >= 2,
            components[components.count - 2] == "api",
            components[components.count - 1] == "v3"
        {
            components.removeLast(2)
        }

        return components.isEmpty
            ? ""
            : "/" + components.joined(separator: "/")
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)

        do {
            try self.init(value)
        } catch {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: error.description
            )
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(siteURL.absoluteString)
    }
}
