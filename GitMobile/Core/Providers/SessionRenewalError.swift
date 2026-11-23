import Foundation

/// Session-renewal (OAuth refresh) failure. Providers refresh their
/// stored credentials through their own coordinators and map the
/// failure onto these cases.
nonisolated enum SessionRenewalError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case unavailable
    case configuration(RenewalConfigurationError)
    case token(RenewalTokenError)
    case invalidSession
    case storage(CredentialStoreError)

    var description: String {
        switch self {
        case .unavailable:
            "This GitLab session cannot be refreshed. Sign in again."
        case let .configuration(error):
            error.description
        case let .token(error):
            error.description
        case .invalidSession:
            "GitLab returned credentials that could not replace this session."
        case let .storage(error):
            error.description
        }
    }

    var debugDescription: String {
        description
    }

    var errorDescription: String? {
        description
    }
}

/// Renewal configuration failure: host validation, application
/// registration, redirect URI.
nonisolated enum RenewalConfigurationError:
    Error,
    Equatable,
    Sendable,
    CustomStringConvertible
{
    case invalidHost(HostError)
    case missingApplicationID
    case invalidRedirectURI
    case invalidURL

    var description: String {
        switch self {
        case let .invalidHost(error):
            error.description
        case .missingApplicationID:
            "Enter the GitLab OAuth Application ID."
        case .invalidRedirectURI:
            "The \(AppBranding.appName) OAuth redirect URI is invalid."
        case .invalidURL:
            "\(AppBranding.appName) could not build the GitLab OAuth URL."
        }
    }
}

/// Token-exchange failure during sign-in or renewal.
nonisolated enum RenewalTokenError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case configuration(RenewalConfigurationError)
    case invalidApplication
    case invalidGrant
    case applicationUnavailable
    case invalidRequest
    case unsupportedResponse
    case connectivity(URLError.Code)
    case cancelled
    case server(statusCode: Int)
    case http(statusCode: Int)
    case transport

    var description: String {
        switch self {
        case let .configuration(error):
            error.description
        case .invalidApplication:
            "GitLab does not recognize this OAuth Application ID."
        case .invalidGrant:
            "GitLab rejected the OAuth code or refresh token. Start sign-in again and verify the redirect URI."
        case .applicationUnavailable:
            "This GitLab instance does not allow this OAuth application. Ask an administrator to register \(AppBranding.appName) or use an access token."
        case .invalidRequest:
            "GitLab rejected the OAuth setup. Verify that the application is public and uses git-mobile://oauth/callback."
        case .unsupportedResponse:
            "GitLab returned an OAuth token response that \(AppBranding.appName) could not read."
        case let .connectivity(code):
            APIError.connectivity(code).description
        case .cancelled:
            "GitLab sign-in was cancelled."
        case let .server(statusCode):
            "GitLab's OAuth service is temporarily unavailable (HTTP \(statusCode))."
        case let .http(statusCode):
            "GitLab returned an unexpected OAuth response (HTTP \(statusCode))."
        case .transport:
            "The GitLab OAuth request could not be completed."
        }
    }

    var debugDescription: String {
        description
    }

    var errorDescription: String? {
        description
    }
}

/// Credential storage failure (Keychain and encoding).
nonisolated enum CredentialStoreError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case encoding
    case corruptData
    case expiredSession
    case keychain(status: Int32)

    var description: String {
        switch self {
        case .encoding:
            "\(AppBranding.appName) could not securely encode the GitLab session."
        case .corruptData:
            "The stored GitLab session is invalid. Sign in again."
        case .expiredSession:
            "This GitLab session expired. Sign in again."
        case let .keychain(status):
            "The iOS Keychain operation failed (status \(status))."
        }
    }

    var debugDescription: String {
        description
    }

    var errorDescription: String? {
        description
    }
}

/// Host-URL validation failure, shared by providers validating the
/// instance URL the user signs in with.
nonisolated enum HostError: Error, Equatable, Sendable, CustomStringConvertible {
    case empty
    case invalidURL
    case missingHost
    case unsupportedScheme(String)
    case credentialsNotAllowed
    case queryOrFragmentNotAllowed

    var description: String {
        switch self {
        case .empty:
            "The GitLab host is empty."
        case .invalidURL:
            "The GitLab host is not a valid URL."
        case .missingHost:
            "The GitLab URL does not include a host."
        case let .unsupportedScheme(scheme):
            "GitLab hosts must use HTTPS, not \(scheme)."
        case .credentialsNotAllowed:
            "Credentials cannot be included in a GitLab host URL."
        case .queryOrFragmentNotAllowed:
            "A GitLab host URL cannot include a query or fragment."
        }
    }
}
