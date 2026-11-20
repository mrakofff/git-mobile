import Foundation

nonisolated enum GitLabAPIError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case invalidRequest(GitLabRequestConstructionError)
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
            "The host rejected the request (HTTP \(statusCode))."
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
            "The host returned data that this version of \(GitLabAppBranding.appName) could not read."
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
            "\(GitLabAppBranding.appName) could not connect to the host."
        case .networkConnectionLost:
            "The network connection was lost."
        case .secureConnectionFailed,
             .serverCertificateHasBadDate,
             .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid:
            "\(GitLabAppBranding.appName) could not establish a secure connection to the host."
        default:
            "A network error prevented the request."
        }
    }
}
