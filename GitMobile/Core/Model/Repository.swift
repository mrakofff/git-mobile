import Foundation

/// Provider-neutral view-facing repository value types. Mapped from
/// the provider's wire DTOs in the provider adapter; views and models
/// in the repository vertical only ever see these. Decodes like the
/// GitLab REST v4 tree/branch/tag/search payloads.
nonisolated enum RepositoryEntryType:
    Decodable,
    Equatable,
    Hashable,
    Sendable
{
    case tree
    case blob
    case commit
    case unknown(String)

    init(from decoder: any Decoder) throws {
        let value = try decoder
            .singleValueContainer()
            .decode(String.self)

        self = switch value {
        case "tree":
            .tree
        case "blob":
            .blob
        case "commit":
            .commit
        default:
            .unknown(value)
        }
    }
}

nonisolated struct RepositoryEntry:
    Decodable,
    Equatable,
    Hashable,
    Identifiable,
    Sendable
{
    let id: String
    let name: String
    let type: RepositoryEntryType
    let path: String
    let mode: String

    var isDirectory: Bool {
        type == .tree
    }

    var isFile: Bool {
        type == .blob
    }

    var isSubmodule: Bool {
        type == .commit
    }

    var sortPriority: Int {
        switch type {
        case .tree:
            0
        case .blob:
            1
        case .commit:
            2
        case .unknown:
            3
        }
    }

    var systemImage: String {
        switch type {
        case .tree:
            "folder.fill"
        case .blob:
            "doc.text"
        case .commit:
            "shippingbox"
        case .unknown:
            "questionmark.square.dashed"
        }
    }
}

nonisolated struct BlameRange:
    Decodable,
    Equatable,
    Sendable
{
    let commit: Commit
    let lines: [String]

    private enum CodingKeys:
        String,
        CodingKey
    {
        case commit
        case lines
    }
}

nonisolated struct RepositoryFileCommitResponse:
    Decodable,
    Equatable,
    Sendable
{
    let filePath: String
    let branchName: String

    private enum CodingKeys:
        String,
        CodingKey
    {
        case filePath = "file_path"
        case branchName = "branch_name"
    }
}

nonisolated struct RepositoryBranch:
    Decodable,
    Equatable,
    Hashable,
    Identifiable,
    Sendable
{
    let name: String
    let isDefault: Bool
    let isProtected: Bool
    let webURL: URL?

    var id: String {
        name
    }

    var safeWebURL: URL? {
        GitLabWebURL.validated(webURL)
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case isDefault = "default"
        case isProtected = "protected"
        case webURL = "web_url"
    }
}

nonisolated struct RepositorySearchResult:
    Decodable,
    Equatable,
    Hashable,
    Identifiable,
    Sendable
{
    let blobID: String?
    let path: String
    let filename: String?
    let ref: String
    let startLine: Int?
    let projectID: Int

    var id: String {
        "\(ref):\(path)"
    }

    var displayName: String {
        filename?.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).nilIfEmpty
            ?? URL(filePath: path).lastPathComponent
    }

    var parentPath: String {
        let parent = URL(filePath: path)
            .deletingLastPathComponent()
            .relativePath
        return parent == "." ? "" : parent
    }

    private enum CodingKeys: String, CodingKey {
        case blobID = "id"
        case path
        case filename
        case ref
        case startLine = "startline"
        case projectID = "project_id"
    }
}

/// Route to a repository file. Holds the neutral `Project` (readme
/// routing) rather than any wire DTO.
nonisolated struct RepositoryFileRoute:
    Equatable,
    Hashable,
    Sendable
{
    let projectID: Int
    let projectWebURL: URL?
    let ref: String
    let path: String
    let blobID: String?

    init(
        projectID: Int,
        projectWebURL: URL?,
        ref: String,
        path: String,
        blobID: String?
    ) {
        self.projectID = projectID
        self.projectWebURL = projectWebURL
        self.ref = ref
        self.path = path
        self.blobID = blobID
    }

    init?(readmeIn project: Project) {
        guard
            let projectURL = project.safeWebURL,
            let readmeURL = project.safeReadmeURL,
            let ref = project.defaultBranch?
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                ),
            !ref.isEmpty,
            Self.matchesOrigin(
                readmeURL,
                projectURL
            ),
            let projectPath = Self.decodedPath(
                of: projectURL
            ),
            let readmePath = Self.decodedPath(
                of: readmeURL
            )
        else {
            return nil
        }

        let currentMarker =
            projectPath + "/-/blob/" + ref + "/"
        let legacyMarker =
            projectPath + "/blob/" + ref + "/"
        let marker: String
        if readmePath.hasPrefix(currentMarker) {
            marker = currentMarker
        } else if readmePath.hasPrefix(legacyMarker) {
            marker = legacyMarker
        } else {
            return nil
        }

        let path = String(
            readmePath.dropFirst(marker.count)
        )
        guard Self.isSafeRepositoryPath(path) else {
            return nil
        }

        self.init(
            projectID: project.id,
            projectWebURL: projectURL,
            ref: ref,
            path: path,
            blobID: nil
        )
    }

    var fileName: String {
        URL(filePath: path).lastPathComponent
    }

    var parentPath: String {
        let parent = URL(filePath: path)
            .deletingLastPathComponent()
            .relativePath
        return parent == "." ? "" : parent
    }

    var safeWebURL: URL? {
        guard
            let projectWebURL = GitLabWebURL
                .validated(projectWebURL)
        else {
            return nil
        }

        return projectWebURL
            .appending(path: "-")
            .appending(path: "blob")
            .appending(path: ref)
            .appending(path: path)
    }

    var markdownResourceID:
        GitLabMarkdownResourceID
    {
        .repositoryFile(
            projectID: projectID,
            ref: ref,
            path: path,
            blobID: blobID
        )
    }

    private static func matchesOrigin(
        _ lhs: URL,
        _ rhs: URL
    ) -> Bool {
        guard
            let lhs = URLComponents(
                url: lhs,
                resolvingAgainstBaseURL: false
            ),
            let rhs = URLComponents(
                url: rhs,
                resolvingAgainstBaseURL: false
            )
        else {
            return false
        }
        return
            lhs.scheme?.lowercased()
                == rhs.scheme?.lowercased()
            && lhs.host?.lowercased()
                == rhs.host?.lowercased()
            && (lhs.port ?? 443)
                == (rhs.port ?? 443)
    }

    private static func decodedPath(
        of url: URL
    ) -> String? {
        URLComponents(
            url: url,
            resolvingAgainstBaseURL: false
        )?
        .percentEncodedPath
        .removingPercentEncoding
    }

    private static func isSafeRepositoryPath(
        _ path: String
    ) -> Bool {
        !path.isEmpty
            && !path.hasPrefix("/")
            && !path.split(
                separator: "/",
                omittingEmptySubsequences: false
            ).contains {
                $0.isEmpty
                    || $0 == "."
                    || $0 == ".."
            }
    }
}

nonisolated enum RepositoryFilePresentation:
    CaseIterable,
    Equatable,
    Hashable,
    Sendable
{
    case rendered
    case raw

    var title: String {
        switch self {
        case .rendered:
            "Rendered"
        case .raw:
            "Raw"
        }
    }

    var systemImage: String {
        switch self {
        case .rendered:
            "doc.richtext"
        case .raw:
            "doc.plaintext"
        }
    }

    static let maximumRenderedMarkdownByteCount =
        1_024 * 1_024

    static func supportsRenderedMarkdown(
        _ document: GitLabSourceDocument
    ) -> Bool {
        document.language == .markdown
            && document.source.utf8.count
                <= maximumRenderedMarkdownByteCount
    }
}

nonisolated protocol RepositoryBrowsing:
    Sendable
{
    func loadTreePage(
        projectID: Int,
        ref: String,
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<RepositoryEntry>

    func loadTreeFirstPage(
        projectID: Int,
        ref: String,
        path: String,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    RepositoryEntry
                >
            ) async -> Void
    ) async throws(ProviderError)

    func loadBranchesPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<RepositoryBranch>

    func loadBranch(
        projectID: Int,
        name: String
    ) async throws(ProviderError)
        -> RepositoryBranch

    func loadTagsPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<RepositoryTag>

    func loadSearchPage(
        projectID: Int,
        ref: String,
        query: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            RepositorySearchResult
        >

    func loadBlame(
        projectID: Int,
        ref: String,
        path: String
    ) async throws(ProviderError)
        -> [BlameRange]
}

nonisolated protocol RepositorySourceLoading:
    Sendable
{
    func loadSource(
        at route: RepositoryFileRoute
    ) async throws(GitLabRepositorySourceLoadError)
        -> GitLabSourceDocument
}

nonisolated protocol RepositoryFileMutating:
    Sendable
{
    func deleteFile(
        projectID: Int,
        ref: String,
        path: String,
        commitMessage: String
    ) async throws(ProviderError)
        -> RepositoryFileCommitResponse
}

nonisolated protocol RepositoryLoading:
    RepositoryBrowsing,
    RepositorySourceLoading,
    RepositoryFileMutating
{}

extension RepositoryBrowsing {
    func loadTreeFirstPage(
        projectID: Int,
        ref: String,
        path: String,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    RepositoryEntry
                >
            ) async -> Void
    ) async throws(ProviderError) {
        let page = try await loadTreePage(
            projectID: projectID,
            ref: ref,
            path: path,
            after: nil
        )
        await onPage(
            ResourcePageEvent(
                page: page,
                source: .network
            )
        )
    }
}

nonisolated struct RepositoryTag:
    Decodable,
    Equatable,
    Identifiable,
    Sendable
{
    let name: String
    let message: String?
    let commitID: String?
    /// When the tag's commit was created, when the provider serves
    /// it (GitLab does; GitHub's tag list endpoint does not).
    let commitDate: Date?

    var id: String { name }

    var shortCommitID: String? {
        guard
            let commitID,
            commitID.count > 8
        else {
            return commitID
        }
        return String(commitID.prefix(8))
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case message
        case targetCommit = "target_commit"
        case commitDate = "commit_created_at"
    }

    init(
        name: String,
        message: String?,
        commitID: String?,
        commitDate: Date? = nil
    ) {
        self.name = name
        self.message = message
        self.commitID = commitID
        self.commitDate = commitDate
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        name = try container.decode(
            String.self,
            forKey: .name
        )
        message = try container.decodeIfPresent(
            String.self,
            forKey: .message
        )
        // target_commit is a commit object in the API;
        // tolerate an object with "id" or a raw sha string.
        if let commitObject = try? container.nestedContainer(
            keyedBy: CommitObjectKey.self,
            forKey: .targetCommit
        ) {
            commitID = try commitObject.decodeIfPresent(
                String.self,
                forKey: .id
            )
        } else {
            commitID = try container.decodeIfPresent(
                String.self,
                forKey: .targetCommit
            )
        }
        commitDate = try container.decodeIfPresent(
            Date.self,
            forKey: .commitDate
        )
    }

    private enum CommitObjectKey: String, CodingKey {
        case id
    }
}

private nonisolated extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
