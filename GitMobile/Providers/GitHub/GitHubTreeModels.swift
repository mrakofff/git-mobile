import Foundation

// MARK: - Tree

/// GitHub REST v3 git tree entry (`git/trees/{ref}` response).
nonisolated struct GitHubTreeEntry:
    Decodable,
    Equatable,
    Hashable,
    Sendable
{
    /// Git tree object sha; usable in blob requests and as a
    /// directory key for lazy expansion.
    let sha: String
    let path: String
    let mode: String
    let type: String
    let size: Int?

    var isDirectory: Bool {
        type == "tree"
    }

    var isFile: Bool {
        type == "blob"
    }

    var isSubmodule: Bool {
        type == "commit"
    }

    var name: String {
        let components = path.split(separator: "/")
        return components.last.map(String.init) ?? path
    }
}

nonisolated struct GitHubTreeResponse: Decodable, Equatable, Sendable {
    let sha: String
    /// GitHub sets this when the recursive listing was truncated
    /// (>100k entries / 7MB); the spike never requests recursive.
    let truncated: Bool
    let tree: [GitHubTreeEntry]
}

// MARK: - Branches & tags

/// GitHub REST v3 branch list item.
nonisolated struct GitHubBranch:
    Decodable,
    Equatable,
    Sendable
{
    let name: String
    let commitSHA: String
    let isProtected: Bool

    private enum CodingKeys: String, CodingKey {
        case name
        case commit
        case isProtected = "protected"
    }

    init(
        name: String,
        commitSHA: String,
        isProtected: Bool
    ) {
        self.name = name
        self.commitSHA = commitSHA
        self.isProtected = isProtected
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        name = try container.decode(String.self, forKey: .name)
        isProtected = try container.decodeIfPresent(
            Bool.self,
            forKey: .isProtected
        ) ?? false

        // The list endpoint nests the commit as {sha, url}. Some
        // installations return the full commit object; tolerate both
        // an object and a raw sha string.
        if
            let commitObject = try? container.nestedContainer(
                keyedBy: CommitSHAKey.self,
                forKey: .commit
            )
        {
            commitSHA = try commitObject.decode(
                String.self,
                forKey: .sha
            )
        } else {
            commitSHA = try container.decode(
                String.self,
                forKey: .commit
            )
        }
    }

    private enum CommitSHAKey: String, CodingKey {
        case sha
    }
}

/// GitHub REST v3 tag list item. No message/author fields exist on
/// the list endpoint (unlike GitLab) — details come from releases.
nonisolated struct GitHubTag:
    Decodable,
    Equatable,
    Sendable
{
    let name: String
    let commitSHA: String?

    private enum CodingKeys: String, CodingKey {
        case name
        case commit
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        name = try container.decode(String.self, forKey: .name)

        if
            let commitObject = try? container.nestedContainer(
                keyedBy: CommitSHAKey.self,
                forKey: .commit
            )
        {
            commitSHA = try commitObject.decodeIfPresent(
                String.self,
                forKey: .sha
            )
        } else {
            commitSHA = try container.decodeIfPresent(
                String.self,
                forKey: .commit
            )
        }
    }

    private enum CommitSHAKey: String, CodingKey {
        case sha
    }
}
