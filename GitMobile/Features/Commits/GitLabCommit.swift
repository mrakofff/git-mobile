import Foundation

/// GitLab REST v4 commit object DTO (wire). Mapped to the neutral
/// `Commit` view type in the provider adapter.
nonisolated struct GitLabCommit:
    Decodable,
    Equatable,
    Identifiable,
    Sendable
{
    let id: String
    let shortID: String
    let title: String
    let authorName: String
    let authorEmail: String
    let authoredDate: Date
    let committerName: String
    let committerEmail: String
    let committedDate: Date
    let message: String
    let parentIDs: [String]
    let webURL: URL?

    var safeWebURL: URL? {
        GitLabWebURL.validated(webURL)
    }

    var authorMark: String {
        let components = authorName
            .components(
                separatedBy:
                    CharacterSet
                    .alphanumerics
                    .inverted
            )
            .filter { !$0.isEmpty }

        guard let first = components.first else {
            return "?"
        }
        guard
            let last =
                components.dropFirst().last
        else {
            return String(first.prefix(2))
                .uppercased()
        }

        return (
            String(first.prefix(1))
                + String(last.prefix(1))
        )
        .uppercased()
    }

    private enum CodingKeys:
        String,
        CodingKey
    {
        case id
        case shortID = "short_id"
        case title
        case authorName = "author_name"
        case authorEmail = "author_email"
        case authoredDate = "authored_date"
        case committerName = "committer_name"
        case committerEmail = "committer_email"
        case committedDate = "committed_date"
        case message
        case parentIDs = "parent_ids"
        case webURL = "web_url"
    }
}

nonisolated struct GitLabCommitPage:
    Equatable,
    Sendable
{
    let commits: [GitLabCommit]
    let nextPageURL: URL?
}

nonisolated struct GitLabCommitDiffRoute:
    Equatable,
    Hashable,
    Sendable
{
    let projectID: Int
    let commitSHA: String
}
