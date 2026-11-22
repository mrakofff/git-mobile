import Foundation

/// The single error type the provider seam speaks: every provider
/// maps its own wire failures into it. Mirrors the cases across
/// providers (API failures, session renewal, access level) while
/// staying provider-agnostic.
nonisolated enum ProviderError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case api(APIError)
    case sessionRenewal(SessionRenewalError)
    case insufficientAccess(
        required: RequestAccess
    )

    var description: String {
        switch self {
        case let .api(error):
            error.description
        case let .sessionRenewal(error):
            error.description
        case .insufficientAccess:
            "This action requires API write access. "
                + "Sign in with OAuth or a personal access token "
                + "that includes the api scope."
        }
    }

    var debugDescription: String {
        description
    }

    var errorDescription: String? {
        description
    }

    var requiresReauthentication: Bool {
        switch self {
        case .api(.unauthenticated),
             .sessionRenewal(.unavailable),
             .sessionRenewal(.token(.invalidGrant)):
            true
        default:
            false
        }
    }
}

/// Wire-level API failure: transport, HTTP status classes, decoding.
/// Providers map their own wire errors onto it.
nonisolated enum APIError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case invalidRequest(RequestConstructionError)
    case unauthenticated
    case forbidden
    case notFound
    case validation(statusCode: Int)
    case rateLimited(retryAfterSeconds: Int?)
    case server(statusCode: Int)
    case http(statusCode: Int)
    case connectivity(URLError.Code)
    case cancelled
    case invalidResponse
    case decoding
    case transport

    var description: String {
        switch self {
        case let .invalidRequest(error):
            error.description
        case .unauthenticated:
            "Your session is no longer valid. Sign in again."
        case .forbidden:
            "Your account does not have permission to do that."
        case .notFound:
            "The host could not find that resource, or you cannot access it."
        case let .validation(statusCode):
            switch statusCode {
            case 409:
                "The host refused this because the item is in a conflicting state, for example already running or already finished (HTTP 409)."
            case 422:
                "The host could not process this request, the item may no longer allow it (HTTP 422)."
            default:
                "The host rejected the request (HTTP \(statusCode))."
            }
        case let .rateLimited(retryAfterSeconds):
            if let retryAfterSeconds {
                "The host is receiving too many requests. Try again in \(retryAfterSeconds) seconds."
            } else {
                "The host is receiving too many requests. Try again later."
            }
        case let .server(statusCode):
            "The host is temporarily unavailable (HTTP \(statusCode))."
        case let .http(statusCode):
            "The host returned an unexpected response (HTTP \(statusCode))."
        case let .connectivity(code):
            Self.connectivityDescription(for: code)
        case .cancelled:
            "The request was cancelled."
        case .invalidResponse:
            "The host returned an invalid network response."
        case .decoding:
            "The host returned data that this version of \(AppBranding.appName) could not read."
        case .transport:
            "The request could not be completed."
        }
    }

    var debugDescription: String {
        description
    }

    var errorDescription: String? {
        description
    }

    static func httpStatus(
        _ statusCode: Int,
        retryAfterSeconds: Int? = nil
    ) -> Self {
        switch statusCode {
        case 400, 409, 422:
            .validation(
                statusCode: statusCode
            )
        case 401:
            .unauthenticated
        case 403:
            .forbidden
        case 404:
            .notFound
        case 429:
            .rateLimited(
                retryAfterSeconds:
                    retryAfterSeconds
            )
        case 500...599:
            .server(
                statusCode: statusCode
            )
        default:
            .http(
                statusCode: statusCode
            )
        }
    }

    private static func connectivityDescription(for code: URLError.Code) -> String {
        switch code {
        case .notConnectedToInternet:
            "Connect to the internet and try again."
        case .timedOut:
            "The request timed out."
        case .cannotFindHost:
            "The host could not be found."
        case .cannotConnectToHost:
            "\(AppBranding.appName) could not connect to the host."
        case .networkConnectionLost:
            "The network connection was lost."
        case .secureConnectionFailed,
             .serverCertificateHasBadDate,
             .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid:
            "\(AppBranding.appName) could not establish a secure connection to the host."
        default:
            "A network error prevented the request."
        }
    }
}

/// Request-URL construction failure, shared by providers that build
/// percent-encoded path/request URLs from host + path components.
nonisolated enum RequestConstructionError: Error, Equatable, Sendable, CustomStringConvertible {
    case emptyPathComponent
    case invalidPathComponent(String)
    case invalidURL
    case untrustedPaginationURL

    var description: String {
        switch self {
        case .emptyPathComponent:
            "GitLab API paths cannot contain an empty component."
        case let .invalidPathComponent(component):
            "The GitLab API path component could not be encoded: \(component)"
        case .invalidURL:
            "The GitLab API request URL could not be constructed."
        case .untrustedPaginationURL:
            "GitLab returned an untrusted pagination URL."
        }
    }
}

/// Access level a request needs; providers gate capabilities on it.
nonisolated enum RequestAccess:
    Equatable,
    Sendable
{
    case read
    case write
}
