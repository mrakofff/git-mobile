import Foundation
import os

// MARK: - Source entries

nonisolated extension RepositoryEntry {
    /// Maps a `src` listing item onto the neutral view type. Bitbucket
    /// gives every entry the same commit hash, so the unique path is
    /// the identity; `mode` is derived from `attributes` because the
    /// API has no git file mode.
    init(_ entry: BitbucketSourceEntry) {
        let isSubmodule = entry.attributes.contains("subrepository")
        let type: RepositoryEntryType =
            if entry.isDirectory {
                .tree
            } else if isSubmodule {
                .commit
            } else if entry.isFile {
                .blob
            } else {
                .unknown(entry.type ?? "")
            }

        let mode =
            if entry.isDirectory {
                "040000"
            } else if isSubmodule {
                "160000"
            } else if entry.attributes.contains("link") {
                "120000"
            } else if entry.attributes.contains("executable") {
                "100755"
            } else {
                "100644"
            }

        self.init(
            id: entry.path,
            name: entry.name,
            type: type,
            path: entry.path,
            mode: mode
        )
    }
}

// MARK: - Branches and tags

nonisolated extension RepositoryBranch {
    /// Maps a Bitbucket branch. The default branch comes from the
    /// repository's `mainbranch`; Bitbucket has no `protected` flag,
    /// so it is never set.
    init(
        _ branch: BitbucketBranch,
        repositoryPath: String,
        defaultBranchName: String?
    ) {
        self.init(
            name: branch.name,
            isDefault: branch.name == defaultBranchName,
            isProtected: false,
            webURL: BitbucketRepositoryPath.webURL(
                repositoryPath: repositoryPath,
                branch: branch.name
            )
        )
    }
}

nonisolated extension RepositoryTag {
    /// Maps a Bitbucket tag: unlike GitHub's list it carries the tag
    /// message and date.
    init(_ tag: BitbucketTag) {
        self.init(
            name: tag.name,
            message: tag.message?.nilIfBlank,
            commitID: tag.commitHash,
            commitDate: tag.date
        )
    }
}

nonisolated extension BitbucketRepositoryPath {
    static func webURL(
        repositoryPath: String,
        branch: String
    ) -> URL? {
        URL(string: "https://bitbucket.org")?
            .appending(path: repositoryPath)
            .appending(path: "branch")
            .appending(path: branch)
    }
}

// MARK: - Commits

nonisolated extension BitbucketCommit {
    /// `author.user.display_name` when the email is linked to an
    /// account, else the name parsed from `author.raw`.
    var authorName: String {
        authorUser?.displayName?.nilIfBlank
            ?? Self.parseAuthor(raw: authorRaw).name
            ?? "Unknown"
    }

    var authorEmail: String {
        Self.parseAuthor(raw: authorRaw).email ?? ""
    }

    /// `"Name <email>"`; a bare string is taken as the name.
    static func parseAuthor(
        raw: String?
    ) -> (name: String?, email: String?) {
        guard let raw = raw?.nilIfBlank else {
            return (nil, nil)
        }
        guard
            raw.hasSuffix(">"),
            let open = raw.lastIndex(of: "<")
        else {
            return (raw, nil)
        }

        let name = raw[..<open]
            .trimmingCharacters(in: .whitespaces)
        let email = raw[raw.index(after: open)..<raw.index(before: raw.endIndex)]
            .trimmingCharacters(in: .whitespaces)
        return (
            name.nilIfBlank ?? email.nilIfBlank,
            email.nilIfBlank
        )
    }
}

nonisolated extension Commit {
    /// Maps a Bitbucket commit. The list carries no committer, so the
    /// author stands in for it.
    init(_ commit: BitbucketCommit) {
        let date = commit.date ?? Date(timeIntervalSince1970: 0)
        self.init(
            id: commit.hash,
            shortID: String(commit.hash.prefix(8)),
            title: commit.title,
            authorName: commit.authorName,
            authorEmail: commit.authorEmail,
            authoredDate: date,
            committerName: commit.authorName,
            committerEmail: commit.authorEmail,
            committedDate: date,
            message: commit.message,
            parentIDs: commit.parentHashes,
            webURL: commit.htmlURL
        )
    }
}

private nonisolated extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - Shared lookups

/// Default branch names (`mainbranch`) by `workspace/slug`, so listing
/// branches or commits costs one repository request per session.
nonisolated final class BitbucketDefaultBranchCache: Sendable {
    private let names = OSAllocatedUnfairLock<[String: String]>(
        initialState: [:]
    )

    /// `nil` for an empty repository (no `mainbranch`); that answer is
    /// not cached, so a first push is picked up.
    func name<Transport: HTTPTransport>(
        repositoryPath: String,
        client: BitbucketRESTClient<Transport>
    ) async throws(BitbucketRESTClientError) -> String? {
        if let cached = names.withLock({ $0[repositoryPath] }) {
            return cached
        }

        let repository = try await client.send(
            BitbucketRepositoryEndpoint.repository(repositoryPath)
        )
        guard let name = repository.mainBranchName else {
            return nil
        }
        names.withLock { $0[repositoryPath] = name }
        return name
    }
}

nonisolated extension BitbucketRESTClient {
    /// `src` cannot address a ref with a slash, so such a ref is
    /// replaced by the hash of its tip commit; any other ref is used
    /// as given.
    func sourceRevision(
        repositoryPath: String,
        ref: String
    ) async throws(BitbucketRESTClientError) -> String {
        guard BitbucketRepositoryEndpoint.needsHashRevision(ref) else {
            return ref
        }

        let page = try await send(
            BitbucketRepositoryEndpoint.tip(
                repositoryPath: repositoryPath,
                ref: ref
            )
        )
        guard let hash = page.values.first?.hash else {
            throw .notFound
        }
        return hash
    }
}
