import Foundation

// GitHub notifications wire models for the Inbox adapter (G5). The
// shapes follow `GET /notifications` in the REST API docs; the Inbox
// UI speaks the GitLab-shaped `GitLabTodo`, so the adapter below maps
// onto it instead of renaming anything.

/// `repository` embedded in a notification thread (reduced shape).
nonisolated struct GitHubNotificationRepository:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let name: String
    let fullName: String
    let owner: GitHubUserSummary?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case fullName = "full_name"
        case owner
    }
}

/// `subject` embedded in a notification thread. `title`, `url` and
/// `type` are the fields the app acts on; `latest_comment_url` is kept
/// optional because the docs do not guarantee its presence.
nonisolated struct GitHubNotificationSubject:
    Decodable,
    Equatable,
    Sendable
{
    let title: String
    let url: URL?
    let latestCommentURL: URL?
    /// `Issue`, `PullRequest`, `CheckSuite`, `Release`,
    /// `Discussion`, `Commit`; unknown values read as `nil` so a new
    /// subject never fails the payload.
    let type: String?

    private enum CodingKeys: String, CodingKey {
        case title
        case url
        case latestCommentURL = "latest_comment_url"
        case type
    }
}

/// One thread of `GET /notifications`.
nonisolated struct GitHubNotification:
    Decodable,
    Equatable,
    Identifiable,
    Sendable
{
    let id: Int
    let unread: Bool
    /// `assign`, `mention`, `review_requested`, `comment`,
    /// `ci_activity`, … unknown values stay raw and render
    /// capitalized like the unknown GitLab todo actions.
    let reason: String?
    let updatedAt: Date
    let lastReadAt: Date?
    let subject: GitHubNotificationSubject
    let repository: GitHubNotificationRepository
    let threadURL: URL?

    private enum CodingKeys: String, CodingKey {
        case id
        case unread
        case reason
        case updatedAt = "updated_at"
        case lastReadAt = "last_read_at"
        case subject
        case repository
        case threadURL = "url"
    }
}

/// The notifications list payload carries no issue/PR number: the
/// mapping reads it out of the subject's REST path instead
/// (`…/issues/15126`, `…/pulls/15150`).
nonisolated extension GitHubNotificationSubject {
    /// Issue/PR number from the API path, if it ends in one.
    var number: Int? {
        guard
            let last = url?.pathComponents.last,
            let number = Int(last)
        else {
            return nil
        }
        return number
    }
}
