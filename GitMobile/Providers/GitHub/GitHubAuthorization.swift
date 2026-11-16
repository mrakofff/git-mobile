import Foundation

nonisolated enum GitHubAuthorization:
    Sendable,
    Equatable,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case personalAccessToken(String)

    var description: String {
        switch self {
        case .personalAccessToken:
            "Personal access token (<redacted>)"
        }
    }

    var debugDescription: String {
        description
    }

    var headerValue: String {
        switch self {
        case let .personalAccessToken(token):
            "Bearer \(token)"
        }
    }
}
