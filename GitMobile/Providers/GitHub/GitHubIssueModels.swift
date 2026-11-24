import Foundation

// GitHub REST v3 Issues and Issue comments wire models.
// https://docs.github.com/en/rest/issues/issues
// https://docs.github.com/en/rest/issues/comments

private nonisolated extension KeyedDecodingContainer {
    /// Optional field that never fails the whole payload: a wrong
    /// type or malformed value becomes `nil`.
    func lossy<Value: Decodable>(
        _ type: Value.Type,
        forKey key: Key
    ) -> Value? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}

// MARK: - User

/// The `simple-user` object embedded in issues and comments. Unlike
/// the sign-in `GitHubUserSummary` it carries `html_url`/`type` and
/// never a profile `name`.
nonisolated struct GitHubIssueUser:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let login: String
    let avatarURL: URL?
    let htmlURL: URL?

    private enum CodingKeys: String, CodingKey {
        case id
        case login
        case avatarURL = "avatar_url"
        case htmlURL = "html_url"
    }

    init(
        id: Int,
        login: String,
        avatarURL: URL? = nil,
        htmlURL: URL? = nil
    ) {
        self.id = id
        self.login = login
        self.avatarURL = avatarURL
        self.htmlURL = htmlURL
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        login = try container.decode(
            String.self,
            forKey: .login
        )
        avatarURL = container.lossy(
            URL.self,
            forKey: .avatarURL
        )
        htmlURL = container.lossy(
            URL.self,
            forKey: .htmlURL
        )
    }
}

// MARK: - Reactions

/// The `reaction-rollup` object: per-content counters only (the
/// users behind them need a separate request per resource).
nonisolated struct GitHubReactionRollup:
    Decodable,
    Equatable,
    Sendable
{
    /// Counters in the order GitHub shows its reaction picker.
    static let contents: [String] = [
        "+1", "-1", "laugh", "hooray",
        "confused", "heart", "rocket", "eyes",
    ]

    let totalCount: Int
    /// Non-zero counters keyed by GitHub content (`+1`, `-1`,
    /// `laugh`, `hooray`, `confused`, `heart`, `rocket`, `eyes`).
    let counts: [String: Int]

    init(totalCount: Int, counts: [String: Int]) {
        self.totalCount = totalCount
        self.counts = counts
    }

    private struct DynamicKey: CodingKey {
        let stringValue: String
        let intValue: Int? = nil

        init?(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) {
            nil
        }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: DynamicKey.self
        )
        var counts: [String: Int] = [:]
        for content in Self.contents {
            guard
                let key = DynamicKey(stringValue: content),
                let count = try? container.decode(
                    Int.self,
                    forKey: key
                ),
                count > 0
            else {
                continue
            }
            counts[content] = count
        }
        self.counts = counts
        totalCount =
            DynamicKey(stringValue: "total_count").flatMap {
                try? container.decode(Int.self, forKey: $0)
            } ?? counts.values.reduce(0, +)
    }
}

/// The reaction `POST …/reactions` answers with. Repeating a reaction
/// the user already added answers 200 with the same object.
nonisolated struct GitHubReaction:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let content: String
    let user: GitHubIssueUser?
    let createdAt: Date

    private enum CodingKeys: String, CodingKey {
        case id
        case content
        case user
        case createdAt = "created_at"
    }
}

// MARK: - Issue

nonisolated struct GitHubIssueLabel:
    Decodable,
    Equatable,
    Sendable
{
    let name: String
    let color: String?

    private enum CodingKeys: String, CodingKey {
        case name
        case color
    }

    init(name: String, color: String? = nil) {
        self.name = name
        self.color = color
    }

    /// Labels are objects in current API versions; a bare string is
    /// tolerated for older payloads.
    init(from decoder: any Decoder) throws {
        if
            let single = try? decoder.singleValueContainer(),
            let name = try? single.decode(String.self)
        {
            self.init(name: name)
            return
        }
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        self.init(
            name: try container.decode(
                String.self,
                forKey: .name
            ),
            color: try? container.decodeIfPresent(
                String.self,
                forKey: .color
            )
        )
    }
}

nonisolated struct GitHubMilestone:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let number: Int
    let title: String
    let state: String
    let dueOn: Date?

    private enum CodingKeys: String, CodingKey {
        case id
        case number
        case title
        case state
        case dueOn = "due_on"
    }

    init(
        id: Int,
        number: Int,
        title: String,
        state: String,
        dueOn: Date? = nil
    ) {
        self.id = id
        self.number = number
        self.title = title
        self.state = state
        self.dueOn = dueOn
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        number = try container.decode(
            Int.self,
            forKey: .number
        )
        title = try container.decode(
            String.self,
            forKey: .title
        )
        state = try container.decodeIfPresent(
            String.self,
            forKey: .state
        ) ?? "open"
        dueOn = container.lossy(Date.self, forKey: .dueOn)
    }
}

/// One item of `GET /repos/{owner}/{repo}/issues` or
/// `GET /repos/{owner}/{repo}/issues/{number}`. The list endpoint also
/// returns pull requests; `isPullRequest` marks them.
nonisolated struct GitHubIssue:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let number: Int
    let title: String
    let body: String?
    /// `open` or `closed`.
    let state: String
    /// `completed`, `not_planned`, `reopened` (null while never closed).
    let stateReason: String?
    let user: GitHubIssueUser?
    let labels: [GitHubIssueLabel]
    let assignees: [GitHubIssueUser]
    let milestone: GitHubMilestone?
    let comments: Int
    let createdAt: Date
    let updatedAt: Date
    let closedAt: Date?
    let htmlURL: URL?
    let isPullRequest: Bool
    /// Only pull request payloads carry `draft`.
    let isDraft: Bool
    let reactions: GitHubReactionRollup?
    let authorAssociation: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case number
        case title
        case body
        case state
        case stateReason = "state_reason"
        case user
        case labels
        case assignees
        case milestone
        case comments
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case closedAt = "closed_at"
        case htmlURL = "html_url"
        case pullRequest = "pull_request"
        case draft
        case reactions
        case authorAssociation = "author_association"
    }

    init(
        id: Int,
        number: Int,
        title: String,
        body: String? = nil,
        state: String,
        stateReason: String? = nil,
        user: GitHubIssueUser? = nil,
        labels: [GitHubIssueLabel] = [],
        assignees: [GitHubIssueUser] = [],
        milestone: GitHubMilestone? = nil,
        comments: Int = 0,
        createdAt: Date,
        updatedAt: Date,
        closedAt: Date? = nil,
        htmlURL: URL? = nil,
        isPullRequest: Bool = false,
        isDraft: Bool = false,
        reactions: GitHubReactionRollup? = nil,
        authorAssociation: String? = nil
    ) {
        self.id = id
        self.number = number
        self.title = title
        self.body = body
        self.state = state
        self.stateReason = stateReason
        self.user = user
        self.labels = labels
        self.assignees = assignees
        self.milestone = milestone
        self.comments = comments
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.closedAt = closedAt
        self.htmlURL = htmlURL
        self.isPullRequest = isPullRequest
        self.isDraft = isDraft
        self.reactions = reactions
        self.authorAssociation = authorAssociation
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        number = try container.decode(
            Int.self,
            forKey: .number
        )
        title = try container.decode(
            String.self,
            forKey: .title
        )
        body = try container.decodeIfPresent(
            String.self,
            forKey: .body
        )
        state = try container.decode(
            String.self,
            forKey: .state
        )
        stateReason = container.lossy(
            String.self,
            forKey: .stateReason
        )
        user = container.lossy(
            GitHubIssueUser.self,
            forKey: .user
        )
        labels =
            (try? container.decodeIfPresent(
                [GitHubIssueLabel].self,
                forKey: .labels
            )) ?? []
        assignees =
            (try? container.decodeIfPresent(
                [GitHubIssueUser].self,
                forKey: .assignees
            )) ?? []
        milestone = container.lossy(
            GitHubMilestone.self,
            forKey: .milestone
        )
        comments = try container.decodeIfPresent(
            Int.self,
            forKey: .comments
        ) ?? 0
        createdAt = try container.decode(
            Date.self,
            forKey: .createdAt
        )
        updatedAt = try container.decode(
            Date.self,
            forKey: .updatedAt
        )
        closedAt = container.lossy(
            Date.self,
            forKey: .closedAt
        )
        htmlURL = container.lossy(
            URL.self,
            forKey: .htmlURL
        )
        isPullRequest = container.contains(.pullRequest)
        isDraft = container.lossy(Bool.self, forKey: .draft) ?? false
        reactions = container.lossy(
            GitHubReactionRollup.self,
            forKey: .reactions
        )
        authorAssociation = container.lossy(
            String.self,
            forKey: .authorAssociation
        )
    }
}

// MARK: - Comment

/// One item of `GET /repos/{owner}/{repo}/issues/{number}/comments`.
nonisolated struct GitHubIssueComment:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let body: String
    let user: GitHubIssueUser?
    let createdAt: Date
    let updatedAt: Date
    let htmlURL: URL?
    let reactions: GitHubReactionRollup?
    let authorAssociation: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case body
        case user
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case htmlURL = "html_url"
        case reactions
        case authorAssociation = "author_association"
    }

    init(
        id: Int,
        body: String,
        user: GitHubIssueUser? = nil,
        createdAt: Date,
        updatedAt: Date,
        htmlURL: URL? = nil,
        reactions: GitHubReactionRollup? = nil,
        authorAssociation: String? = nil
    ) {
        self.id = id
        self.body = body
        self.user = user
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.htmlURL = htmlURL
        self.reactions = reactions
        self.authorAssociation = authorAssociation
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        body = try container.decodeIfPresent(
            String.self,
            forKey: .body
        ) ?? ""
        user = container.lossy(
            GitHubIssueUser.self,
            forKey: .user
        )
        createdAt = try container.decode(
            Date.self,
            forKey: .createdAt
        )
        updatedAt = try container.decode(
            Date.self,
            forKey: .updatedAt
        )
        htmlURL = container.lossy(
            URL.self,
            forKey: .htmlURL
        )
        reactions = container.lossy(
            GitHubReactionRollup.self,
            forKey: .reactions
        )
        authorAssociation = container.lossy(
            String.self,
            forKey: .authorAssociation
        )
    }
}

nonisolated extension GitHubIssue {
    /// Search payloads identify the repository by `owner/name` in
    /// `repository_url` and no id: the path is what lists, routes
    /// and web links are built from.
    var repositoryURL: URL? {
        htmlURL.map { url in
            var components = URLComponents(
                url: url,
                resolvingAgainstBaseURL: false
            )!
            components.path = "/repos/"
                + (components.path
                    .split(separator: "/")
                    .suffix(2)
                    .joined(separator: "/"))
            components.query = nil
            return components.url!
        }
    }

    var isPullRequestFlag: Bool {
        isPullRequest
    }
}

// MARK: - Search (open issue counter)

/// `GET /search/issues` reduced to the total the counter needs.
nonisolated struct GitHubIssueSearchTotal:
    Decodable,
    Equatable,
    Sendable
{
    let totalCount: Int

    private enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
    }
}
