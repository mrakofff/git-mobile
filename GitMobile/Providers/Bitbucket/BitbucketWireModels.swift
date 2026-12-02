import Foundation

// Bitbucket Cloud REST 2.0 wire models. Tolerant readers: only fields
// the app can use are declared, everything but the identity of an object
// is optional, and unknown keys are ignored.

// MARK: - Shared

/// `{"href": "https://…"}` inside `links`; an unparsable href is nil.
private nonisolated struct BitbucketLink: Decodable, Sendable {
    let href: URL?

    private enum CodingKeys: String, CodingKey {
        case href
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        href = try? container.decodeIfPresent(URL.self, forKey: .href)
    }
}

/// The `links` block shared by users, workspaces and repositories.
private nonisolated struct BitbucketLinks: Decodable, Sendable {
    let html: BitbucketLink?
    let avatar: BitbucketLink?

    private enum CodingKeys: String, CodingKey {
        case html
        case avatar
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        html = try? container.decodeIfPresent(
            BitbucketLink.self,
            forKey: .html
        )
        avatar = try? container.decodeIfPresent(
            BitbucketLink.self,
            forKey: .avatar
        )
    }
}

/// `{"path": "…"}` objects (`old`/`new` in diffstat) and `{"name": "…"}`
/// objects (`mainbranch`) carry one string we care about.
private nonisolated struct BitbucketNamedRef: Decodable, Sendable {
    let name: String?
    let path: String?
    let hash: String?
}

// MARK: - User

/// `GET /user`, and the nested `owner` / `author.user` / `tagger.user`.
nonisolated struct BitbucketUser:
    Decodable,
    Equatable,
    Sendable
{
    /// Braced UUID, e.g. `{xxxxxxxx-xxxx-…}`.
    let uuid: String
    let accountID: String?
    let displayName: String?
    let nickname: String?
    let username: String?
    let avatarURL: URL?
    let htmlURL: URL?

    private enum CodingKeys: String, CodingKey {
        case uuid
        case accountID = "account_id"
        case displayName = "display_name"
        case nickname
        case username
        case links
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        uuid = try container.decode(String.self, forKey: .uuid)
        accountID = try container.decodeIfPresent(
            String.self,
            forKey: .accountID
        )
        displayName = try container.decodeIfPresent(
            String.self,
            forKey: .displayName
        )
        nickname = try container.decodeIfPresent(
            String.self,
            forKey: .nickname
        )
        username = try container.decodeIfPresent(
            String.self,
            forKey: .username
        )
        let links = try? container.decodeIfPresent(
            BitbucketLinks.self,
            forKey: .links
        )
        avatarURL = links?.avatar?.href
        htmlURL = links?.html?.href
    }
}

// MARK: - Workspace

nonisolated struct BitbucketWorkspace:
    Decodable,
    Equatable,
    Sendable
{
    let uuid: String?
    let slug: String
    let name: String?
    let avatarURL: URL?

    private enum CodingKeys: String, CodingKey {
        case uuid
        case slug
        case name
        case links
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        uuid = try container.decodeIfPresent(
            String.self,
            forKey: .uuid
        )
        slug = try container.decode(String.self, forKey: .slug)
        name = try container.decodeIfPresent(
            String.self,
            forKey: .name
        )
        let links = try? container.decodeIfPresent(
            BitbucketLinks.self,
            forKey: .links
        )
        avatarURL = links?.avatar?.href
    }
}

/// `GET /user/workspaces` item: the only way to discover where the
/// user's repositories live.
nonisolated struct BitbucketWorkspaceAccess:
    Decodable,
    Equatable,
    Sendable
{
    let administrator: Bool
    let workspace: BitbucketWorkspace

    private enum CodingKeys: String, CodingKey {
        case administrator
        case workspace
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        administrator = try container.decodeIfPresent(
            Bool.self,
            forKey: .administrator
        ) ?? false
        workspace = try container.decode(
            BitbucketWorkspace.self,
            forKey: .workspace
        )
    }
}

// MARK: - Repository

/// `GET /repositories/{workspace}` item. No star count, `protected`
/// flag or archived state exists on Bitbucket.
nonisolated struct BitbucketRepository:
    Decodable,
    Equatable,
    Sendable
{
    let uuid: String
    let slug: String
    /// `workspace/slug` — the natural key for request paths.
    let fullName: String
    let name: String
    let projectDescription: String?
    let isPrivate: Bool
    let language: String?
    let size: Int?
    let createdOn: Date?
    let updatedOn: Date?
    /// Default branch; absent for an empty repository.
    let mainBranchName: String?
    let owner: BitbucketUser?
    let workspace: BitbucketWorkspace?
    let projectKey: String?
    let projectName: String?
    let isFork: Bool
    let htmlURL: URL?
    let avatarURL: URL?

    private enum CodingKeys: String, CodingKey {
        case uuid
        case slug
        case fullName = "full_name"
        case name
        case projectDescription = "description"
        case isPrivate = "is_private"
        case language
        case size
        case createdOn = "created_on"
        case updatedOn = "updated_on"
        case mainBranch = "mainbranch"
        case owner
        case workspace
        case project
        case parent
        case links
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        uuid = try container.decode(String.self, forKey: .uuid)
        slug = try container.decode(String.self, forKey: .slug)
        fullName = try container.decode(
            String.self,
            forKey: .fullName
        )
        name = try container.decodeIfPresent(
            String.self,
            forKey: .name
        ) ?? slug
        projectDescription = try container.decodeIfPresent(
            String.self,
            forKey: .projectDescription
        )
        isPrivate = try container.decodeIfPresent(
            Bool.self,
            forKey: .isPrivate
        ) ?? false
        language = try container.decodeIfPresent(
            String.self,
            forKey: .language
        )
        size = try container.decodeIfPresent(Int.self, forKey: .size)
        createdOn = try container.decodeIfPresent(
            Date.self,
            forKey: .createdOn
        )
        updatedOn = try container.decodeIfPresent(
            Date.self,
            forKey: .updatedOn
        )
        let mainBranch = try? container.decodeIfPresent(
            BitbucketNamedRef.self,
            forKey: .mainBranch
        )
        mainBranchName = mainBranch?.name
        owner = try? container.decodeIfPresent(
            BitbucketUser.self,
            forKey: .owner
        )
        workspace = try? container.decodeIfPresent(
            BitbucketWorkspace.self,
            forKey: .workspace
        )
        let project = try? container.decodeIfPresent(
            BitbucketProjectRef.self,
            forKey: .project
        )
        projectKey = project?.key
        projectName = project?.name
        // `parent` is a repository object on forks; absent or null
        // otherwise (`decodeNil` throws on a missing key → nil → false).
        isFork = (try? container.decodeNil(forKey: .parent)) == false
        let links = try? container.decodeIfPresent(
            BitbucketLinks.self,
            forKey: .links
        )
        htmlURL = links?.html?.href
        avatarURL = links?.avatar?.href
    }

    private struct BitbucketProjectRef: Decodable {
        let key: String?
        let name: String?
    }
}

// MARK: - Source (src)

/// A `src` listing item or the `?format=meta` object of one file. A
/// directory has no `size`; `size` and `attributes` (`binary`, `lfs`,
/// `link`, `executable`, `subrepository`) are the size/binary gate.
nonisolated struct BitbucketSourceEntry:
    Decodable,
    Equatable,
    Sendable
{
    /// `commit_directory` or `commit_file`.
    let type: String?
    let path: String
    let size: Int?
    let attributes: [String]
    let mimetype: String?
    let commitHash: String?
    /// Present on `?format=meta`.
    let hasMalwareWarning: Bool?

    var isDirectory: Bool {
        type == "commit_directory"
    }

    var isFile: Bool {
        type == "commit_file"
    }

    var name: String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case path
        case size
        case attributes
        case mimetype
        case commit
        case hasMalwareWarning = "has_malware_warning"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        type = try container.decodeIfPresent(
            String.self,
            forKey: .type
        )
        path = try container.decode(String.self, forKey: .path)
        size = try container.decodeIfPresent(Int.self, forKey: .size)
        attributes = try container.decodeIfPresent(
            [String].self,
            forKey: .attributes
        ) ?? []
        mimetype = try container.decodeIfPresent(
            String.self,
            forKey: .mimetype
        )
        commitHash = (try? container.decodeIfPresent(
            BitbucketNamedRef.self,
            forKey: .commit
        ))?.hash
        hasMalwareWarning = try container.decodeIfPresent(
            Bool.self,
            forKey: .hasMalwareWarning
        )
    }
}

// MARK: - Commit

/// `GET …/commits[/{revision}]` item and the `target` of a branch.
nonisolated struct BitbucketCommit:
    Decodable,
    Equatable,
    Sendable
{
    let hash: String
    let date: Date?
    let message: String
    /// `"Name <email>"`; the only author data for unlinked emails.
    let authorRaw: String?
    /// Absent when the commit email is not linked to an account.
    let authorUser: BitbucketUser?
    let parentHashes: [String]
    let htmlURL: URL?

    var title: String {
        let trimmed = message.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard
            let firstLine = trimmed.split(
                separator: "\n",
                omittingEmptySubsequences: true
            ).first
        else {
            return "(no commit message)"
        }
        return String(firstLine)
    }

    private enum CodingKeys: String, CodingKey {
        case hash
        case date
        case message
        case author
        case parents
        case links
    }

    private enum AuthorKeys: String, CodingKey {
        case raw
        case user
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        hash = try container.decode(String.self, forKey: .hash)
        date = try container.decodeIfPresent(
            Date.self,
            forKey: .date
        )
        message = try container.decodeIfPresent(
            String.self,
            forKey: .message
        ) ?? ""

        let author = try? container.nestedContainer(
            keyedBy: AuthorKeys.self,
            forKey: .author
        )
        authorRaw = try? author?.decodeIfPresent(
            String.self,
            forKey: .raw
        )
        authorUser = try? author?.decodeIfPresent(
            BitbucketUser.self,
            forKey: .user
        )

        let parents = try? container.decodeIfPresent(
            [BitbucketNamedRef].self,
            forKey: .parents
        )
        parentHashes = parents?.compactMap(\.hash) ?? []

        let links = try? container.decodeIfPresent(
            BitbucketLinks.self,
            forKey: .links
        )
        htmlURL = links?.html?.href
    }
}

// MARK: - Branches & tags

/// `GET …/refs/branches` item. There is no `protected` flag.
nonisolated struct BitbucketBranch:
    Decodable,
    Equatable,
    Sendable
{
    let name: String
    /// Full commit object the branch points at.
    let target: BitbucketCommit?

    var commitHash: String? {
        target?.hash
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case target
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        name = try container.decode(String.self, forKey: .name)
        target = try? container.decodeIfPresent(
            BitbucketCommit.self,
            forKey: .target
        )
    }
}

/// `GET …/refs/tags` item; lightweight tags have no message.
nonisolated struct BitbucketTag:
    Decodable,
    Equatable,
    Sendable
{
    let name: String
    let message: String?
    let date: Date?
    let commitHash: String?

    private enum CodingKeys: String, CodingKey {
        case name
        case message
        case date
        case target
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        name = try container.decode(String.self, forKey: .name)
        message = try container.decodeIfPresent(
            String.self,
            forKey: .message
        )
        date = try container.decodeIfPresent(
            Date.self,
            forKey: .date
        )
        commitHash = (try? container.decodeIfPresent(
            BitbucketNamedRef.self,
            forKey: .target
        ))?.hash
    }
}

// MARK: - Diffstat

/// `GET …/diffstat/{spec}` item. `old` is null for added files and
/// `new` is null for removed ones.
nonisolated struct BitbucketDiffStat:
    Decodable,
    Equatable,
    Sendable
{
    /// `added`, `removed`, `modified` or `renamed`.
    let status: String?
    let linesAdded: Int
    let linesRemoved: Int
    let oldPath: String?
    let newPath: String?

    var path: String? {
        newPath ?? oldPath
    }

    private enum CodingKeys: String, CodingKey {
        case status
        case linesAdded = "lines_added"
        case linesRemoved = "lines_removed"
        case old
        case new
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        status = try container.decodeIfPresent(
            String.self,
            forKey: .status
        )
        linesAdded = try container.decodeIfPresent(
            Int.self,
            forKey: .linesAdded
        ) ?? 0
        linesRemoved = try container.decodeIfPresent(
            Int.self,
            forKey: .linesRemoved
        ) ?? 0
        oldPath = (try? container.decodeIfPresent(
            BitbucketNamedRef.self,
            forKey: .old
        ))?.path
        newPath = (try? container.decodeIfPresent(
            BitbucketNamedRef.self,
            forKey: .new
        ))?.path
    }
}
