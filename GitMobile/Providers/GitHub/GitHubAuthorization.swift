import Foundation

nonisolated enum GitHubAuthorization:
    Sendable,
    Equatable,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case personalAccessToken(String)
    case oauth(String)

    var description: String {
        switch self {
        case .personalAccessToken:
            "Personal access token (<redacted>)"
        case .oauth:
            "OAuth token (<redacted>)"
        }
    }

    var debugDescription: String {
        description
    }

    var headerValue: String {
        switch self {
        case let .personalAccessToken(token),
             let .oauth(token):
            "Bearer \(token)"
        }
    }
}
