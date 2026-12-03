import Foundation

/// Request builders for the repository, commit, branch and tag
/// verticals. Paths are passed unencoded: `BitbucketRESTClient` splits
/// them on `/` and percent-encodes every component (spaces, `#`, `?`,
/// `%`), so a pre-encoded value would be encoded twice.
nonisolated enum BitbucketRepositoryEndpoint {
    /// Bitbucket rejects `pagelen` above 100 with HTTP 400.
    static let treePageLength = "100"
    static let listPageLength = "100"
    static let commitPageLength = "30"

    static func repository(
        _ repositoryPath: String
    ) -> BitbucketRESTRequest<BitbucketRepository> {
        .json(path: "repositories/\(repositoryPath)")
    }

    /// Directory listing. The trailing slash is what makes it a
    /// listing; the root is `src/{revision}/`.
    static func tree(
        repositoryPath: String,
        revision: String,
        path: String
    ) -> BitbucketRESTRequest<BitbucketPage<BitbucketSourceEntry>> {
        let directory = trimmedSlashes(path)
        return .json(
            path: "repositories/\(repositoryPath)/src/\(revision)/"
                + (directory.isEmpty ? "" : directory + "/"),
            query: [("pagelen", treePageLength)]
        )
    }

    /// `?format=meta` is the cheap probe: size and attributes without
    /// the file body.
    static func fileMeta(
        repositoryPath: String,
        revision: String,
        path: String
    ) -> BitbucketRESTRequest<BitbucketSourceEntry> {
        .json(
            path: "repositories/\(repositoryPath)/src/\(revision)/"
                + trimmedSlashes(path),
            query: [("format", "meta")]
        )
    }

    static func fileRaw(
        repositoryPath: String,
        revision: String,
        path: String
    ) -> BitbucketRESTRequest<Data> {
        .data(
            path: "repositories/\(repositoryPath)/src/\(revision)/"
                + trimmedSlashes(path)
        )
    }

    /// Branch history. Always pinned to a branch: without a revision
    /// Bitbucket mixes the commits of every branch. A ref with a slash
    /// (`feature/x`) rides as plain path components, which `commits`
    /// reads back as one revision.
    static func commits(
        repositoryPath: String,
        ref: String?,
        path: String?
    ) -> BitbucketRESTRequest<BitbucketPage<BitbucketCommit>> {
        var query: [(key: String, value: String)] = [
            ("pagelen", commitPageLength)
        ]
        if let path, !path.isEmpty {
            query.append(("path", path))
        }
        return .json(
            path: "repositories/\(repositoryPath)/commits"
                + (ref.map { "/\($0)" } ?? ""),
            query: query
        )
    }

    /// Resolves a branch, tag or hash (slashes allowed) to the hash of
    /// its tip commit.
    static func tip(
        repositoryPath: String,
        ref: String
    ) -> BitbucketRESTRequest<BitbucketPage<BitbucketCommit>> {
        .json(
            path: "repositories/\(repositoryPath)/commits/\(ref)",
            query: [("pagelen", "1")]
        )
    }

    static func branches(
        repositoryPath: String,
        search: String?
    ) -> BitbucketRESTRequest<BitbucketPage<BitbucketBranch>> {
        var query: [(key: String, value: String)] = [
            ("pagelen", listPageLength)
        ]
        if let search = search?.trimmingCharacters(
            in: .whitespacesAndNewlines
        ), !search.isEmpty {
            query.append(("q", "name ~ \(bbqlString(search))"))
        }
        return .json(
            path: "repositories/\(repositoryPath)/refs/branches",
            query: query
        )
    }

    static func branch(
        repositoryPath: String,
        name: String
    ) -> BitbucketRESTRequest<BitbucketBranch> {
        .json(
            path: "repositories/\(repositoryPath)/refs/branches/\(name)"
        )
    }

    /// One-item page: only its `size` (the total) is read.
    static func branchCount(
        repositoryPath: String
    ) -> BitbucketRESTRequest<BitbucketPage<BitbucketBranch>> {
        .json(
            path: "repositories/\(repositoryPath)/refs/branches",
            query: [("pagelen", "1")]
        )
    }

    static func tagCount(
        repositoryPath: String
    ) -> BitbucketRESTRequest<BitbucketPage<BitbucketTag>> {
        .json(
            path: "repositories/\(repositoryPath)/refs/tags",
            query: [("pagelen", "1")]
        )
    }

    static func tags(
        repositoryPath: String
    ) -> BitbucketRESTRequest<BitbucketPage<BitbucketTag>> {
        .json(
            path: "repositories/\(repositoryPath)/refs/tags",
            query: [("pagelen", listPageLength)]
        )
    }

    /// A BBQL string literal: quoted, with `\` and `"` escaped.
    static func bbqlString(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    /// `src` ends the ref at the first slash (live: `src/feature%2Fx/`
    /// and `src/feature/x/` both look up the ref `feature`), so a ref
    /// with a slash must be replaced by its commit hash.
    static func needsHashRevision(_ ref: String) -> Bool {
        ref.contains("/")
    }

    private static func trimmedSlashes(_ path: String) -> String {
        path.split(separator: "/").joined(separator: "/")
    }
}
