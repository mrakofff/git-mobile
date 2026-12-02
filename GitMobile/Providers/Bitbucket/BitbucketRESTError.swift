import Foundation

nonisolated enum BitbucketRESTClientError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case invalidRequest(String)
    case untrustedPaginationURL
    case unauthenticated
    /// `missingScopes` comes from the 403 body's `error.detail.required`
    /// and is empty when the body names none (or is not JSON).
    case forbidden(missingScopes: [String])
    case notFound
    /// Removed functionality (e.g. the issue tracker): decided by the
    /// 410 status, never by the message text.
    case gone
    case rateLimited(retryAfterSeconds: Int?)
    case http(statusCode: Int)
    case connectivity(URLError.Code)
    case cancelled
    case invalidResponse
    case decoding
    case transport

    var description: String {
        switch self {
        case let .invalidRequest(detail):
            "The Bitbucket request could not be constructed: \(detail)."
        case .untrustedPaginationURL:
            "Bitbucket returned an untrusted pagination URL."
        case .unauthenticated:
            "Your Bitbucket API token is no longer valid. Sign in again."
        case let .forbidden(missingScopes):
            if missingScopes.isEmpty {
                "Your Bitbucket account does not have permission to do that."
            } else {
                "Your Bitbucket API token is missing the required scope: "
                    + missingScopes.joined(separator: ", ") + "."
            }
        case .notFound:
            "Bitbucket could not find that resource, or you cannot access it."
        case .gone:
            "This feature is not available on Bitbucket."
        case let .rateLimited(retryAfterSeconds):
            if let retryAfterSeconds {
                "Bitbucket is receiving too many requests. Try again in \(retryAfterSeconds) seconds."
            } else {
                "Bitbucket is receiving too many requests. Try again later."
            }
        case let .http(statusCode):
            "Bitbucket returned an unexpected response (HTTP \(statusCode))."
        case let .connectivity(code):
            GitLabAPIError.connectivity(code).description
        case .cancelled:
            "The Bitbucket request was cancelled."
        case .invalidResponse:
            "Bitbucket returned an invalid network response."
        case .decoding:
            "Bitbucket returned data that this version of \(AppBranding.appName) could not read."
        case .transport:
            "The Bitbucket request could not be completed."
        }
    }

    var debugDescription: String {
        description
    }

    var errorDescription: String? {
        description
    }

    /// Maps a non-2xx response. Bodies are not always JSON (401s come
    /// back empty or as text), so the status alone decides the case and
    /// the body is only mined for the 403 missing-scope names.
    static func httpStatus(
        _ statusCode: Int,
        body: Data = Data(),
        retryAfterSeconds: Int? = nil
    ) -> Self {
        switch statusCode {
        case 401:
            .unauthenticated
        case 403:
            .forbidden(missingScopes: requiredScopes(in: body))
        case 404:
            .notFound
        case 410:
            .gone
        case 429:
            .rateLimited(retryAfterSeconds: retryAfterSeconds)
        default:
            .http(statusCode: statusCode)
        }
    }

    /// `{"type":"error","error":{"message":…,"detail":{"required":[…]}}}`.
    /// `detail` is not always an object, so this stays untyped and
    /// returns `[]` for anything unexpected.
    private static func requiredScopes(in body: Data) -> [String] {
        guard
            let root = try? JSONSerialization.jsonObject(with: body)
                as? [String: Any],
            let error = root["error"] as? [String: Any],
            let detail = error["detail"] as? [String: Any],
            let required = detail["required"] as? [Any]
        else {
            return []
        }

        return required.compactMap { $0 as? String }
    }
}

// MARK: - Provider error mapping

nonisolated extension GitLabAPIError {
    /// Maps a Bitbucket REST failure into the session error the neutral
    /// protocol signatures use (same shape as `.github`).
    static func bitbucket(
        _ error: BitbucketRESTClientError
    ) -> Self {
        switch error {
        case let .invalidRequest(detail):
            .invalidRequest(.invalidPathComponent(detail))
        case .untrustedPaginationURL:
            .invalidRequest(.untrustedPaginationURL)
        case .unauthenticated:
            .unauthenticated
        case .forbidden:
            .forbidden
        case .notFound:
            .notFound
        case .gone:
            .http(statusCode: 410)
        case let .rateLimited(retryAfterSeconds):
            .rateLimited(retryAfterSeconds: retryAfterSeconds)
        case let .http(statusCode) where statusCode >= 500:
            .server(statusCode: statusCode)
        case let .http(statusCode)
        where [400, 409, 422].contains(statusCode):
            .validation(statusCode: statusCode)
        case let .http(statusCode):
            .http(statusCode: statusCode)
        case let .connectivity(code):
            .connectivity(code)
        case .cancelled:
            .cancelled
        case .invalidResponse:
            .invalidResponse
        case .decoding:
            .decoding
        case .transport:
            .transport
        }
    }
}
