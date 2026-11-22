import Foundation

// MARK: - Repository

/// GitHub REST v3 repository object (the `/user/repos` item).
nonisolated struct GitHubRepository:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let name: String
    let fullName: String
    let owner: GitHubUserSummary
    let isPrivate: Bool
    let htmlURL: URL?
    let projectDescription: String?
    let language: String?
    let starCount: Int
    let defaultBranch: String?
    let fork: Bool
    let archived: Bool
    let pushedAt: Date?
    let updatedAt: Date?
    /// `nil` when the payload omits it (minimal list shapes).
    let hasIssues: Bool?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case fullName = "full_name"
        case owner
        case isPrivateFlag = "private"
        case htmlURL = "html_url"
        case projectDescription = "description"
        case language
        case starCount = "stargazers_count"
        case defaultBranch = "default_branch"
        case fork
        case archived
        case pushedAt = "pushed_at"
        case updatedAt = "updated_at"
        case hasIssues = "has_issues"
    }

    static func ==(lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
            && lhs.fullName == rhs.fullName
            && lhs.pushedAt == rhs.pushedAt
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        fullName = try container.decode(
            String.self,
            forKey: .fullName
        )
        owner = try container.decode(
            GitHubUserSummary.self,
            forKey: .owner
        )
        // Minimally-shaped responses (forks list, search results)
        // can omit private/description/etc.
        isPrivate = try container.decodeIfPresent(
            Bool.self,
            forKey: .isPrivateFlag
        ) ?? false
        htmlURL = try container.decodeIfPresent(
            URL.self,
            forKey: .htmlURL
        )
        projectDescription = try container.decodeIfPresent(
            String.self,
            forKey: .projectDescription
        )
        language = try container.decodeIfPresent(
            String.self,
            forKey: .language
        )
        starCount = try container.decodeIfPresent(
            Int.self,
            forKey: .starCount
        ) ?? 0
        defaultBranch = try container.decodeIfPresent(
            String.self,
            forKey: .defaultBranch
        )
        fork = try container.decodeIfPresent(
            Bool.self,
            forKey: .fork
        ) ?? false
        archived = try container.decodeIfPresent(
            Bool.self,
            forKey: .archived
        ) ?? false
        pushedAt = try container.decodeIfPresent(
            Date.self,
            forKey: .pushedAt
        )
        updatedAt = try container.decodeIfPresent(
            Date.self,
            forKey: .updatedAt
        )
        hasIssues = try container.decodeIfPresent(
            Bool.self,
            forKey: .hasIssues
        )
    }
}

// MARK: - Commit

/// GitHub REST v3 commit list item.
nonisolated struct GitHubCommit:
    Decodable,
    Equatable,
    Sendable
{
    let sha: String
    let message: String
    let authorName: String
    let authorEmail: String
    let authorDate: Date
    let committerName: String
    let committerEmail: String
    let committerDate: Date
    let parentSHAs: [String]
    let htmlURL: URL?
    let author: GitHubUserSummary?

    var title: String {
        let message = message.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard
            let firstLine = message.split(
                separator: "\n",
                omittingEmptySubsequences: true
            ).first
        else {
            return "(no commit message)"
        }
        return String(firstLine)
    }

    private enum CodingKeys: String, CodingKey {
        case sha
        case commit
        case parents
        case htmlURL = "html_url"
        case author
    }

    init(
        sha: String,
        message: String,
        authorName: String,
        authorEmail: String,
        authorDate: Date,
        committerName: String,
        committerEmail: String,
        committerDate: Date,
        parentSHAs: [String],
        htmlURL: URL?,
        author: GitHubUserSummary?
    ) {
        self.sha = sha
        self.message = message
        self.authorName = authorName
        self.authorEmail = authorEmail
        self.authorDate = authorDate
        self.committerName = committerName
        self.committerEmail = committerEmail
        self.committerDate = committerDate
        self.parentSHAs = parentSHAs
        self.htmlURL = htmlURL
        self.author = author
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        sha = try container.decode(String.self, forKey: .sha)
        htmlURL = try container.decodeIfPresent(
            URL.self,
            forKey: .htmlURL
        )
        author = try container.decodeIfPresent(
            GitHubUserSummary.self,
            forKey: .author
        )
        let commit = try container.nestedContainer(
            keyedBy: CommitPayloadKey.self,
            forKey: .commit
        )
        message = try commit.decode(String.self, forKey: .message)

        let gitAuthor = try? commit.nestedContainer(
            keyedBy: SignatureKey.self,
            forKey: .author
        )
        let gitCommitter = try? commit.nestedContainer(
            keyedBy: SignatureKey.self,
            forKey: .committer
        )

        func signature(
            _ container: KeyedDecodingContainer<SignatureKey>?,
            fallbackContainer: KeyedDecodingContainer<SignatureKey>?
        ) -> (name: String, email: String, date: Date) {
            // GitHub can omit the author or committer block entirely;
            // fall back to the other side before synthesizing stubs.
            if let signature = signatureContainer(
                container,
                fallback: fallbackContainer
            ) {
                return signature
            }
            return (
                name: "(unknown)",
                email: "",
                date: Date(timeIntervalSince1970: 0)
            )
        }

        func signatureContainer(
            _ primary: KeyedDecodingContainer<SignatureKey>?,
            fallback: KeyedDecodingContainer<SignatureKey>?
        ) -> (name: String, email: String, date: Date)? {
            for candidate in [primary, fallback].compactMap({ $0 }) {
                if
                    let name = try? candidate.decode(
                        String.self,
                        forKey: .name
                    ),
                    let date = try? candidate.decode(
                        Date.self,
                        forKey: .date
                    )
                {
                    let email = (try? candidate.decode(
                        String.self,
                        forKey: .email
                    )) ?? ""
                    return (name, email, date)
                }
            }
            return nil
        }

        let authorSignature = signature(
            gitAuthor,
            fallbackContainer: gitCommitter
        )
        let committerSignature = signature(
            gitCommitter,
            fallbackContainer: gitAuthor
        )

        authorName = authorSignature.name
        authorEmail = authorSignature.email
        authorDate = authorSignature.date
        committerName = committerSignature.name
        committerEmail = committerSignature.email
        committerDate = committerSignature.date

        let parents = try container.decodeIfPresent(
            [ParentSHAKey].self,
            forKey: .parents
        )
        parentSHAs = parents?.map(\.sha) ?? []
    }

    private enum CommitPayloadKey: String, CodingKey {
        case message
        case author
        case committer
    }

    private enum SignatureKey: String, CodingKey {
        case name
        case email
        case date
    }

    private struct ParentSHAKey: Decodable {
        let sha: String
    }
}
