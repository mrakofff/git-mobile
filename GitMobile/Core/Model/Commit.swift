import Foundation

/// Provider-neutral view-facing commit value. Mapped from the
/// provider's wire DTO in the provider adapter; views and models in
/// the commits/repo-history verticals only ever see this type.
/// Decodes like the GitLab REST v4 commit object so blame payloads
/// can decode directly through it.
nonisolated struct Commit:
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

nonisolated struct CommitDiffRoute:
    Equatable,
    Hashable,
    Sendable
{
    let projectID: Int
    let commitSHA: String
}

nonisolated struct LineChanges:
    Equatable,
    Sendable
{
    let additions: Int
    let deletions: Int

    static let zero = Self(
        additions: 0,
        deletions: 0
    )

    static func + (
        lhs: Self,
        rhs: Self
    ) -> Self {
        Self(
            additions:
                lhs.additions
                    + rhs.additions,
            deletions:
                lhs.deletions
                    + rhs.deletions
        )
    }
}

nonisolated extension GitLabDiffFile {
    var lineChanges: LineChanges {
        var additions = 0
        var deletions = 0
        var isInsideHunk = false

        for line in diff.split(
            separator: "\n",
            omittingEmptySubsequences: false
        ) {
            if line.hasPrefix("@@") {
                isInsideHunk = true
                continue
            }
            guard isInsideHunk else {
                continue
            }

            switch line.first {
            case "+":
                additions += 1
            case "-":
                deletions += 1
            default:
                break
            }
        }

        return LineChanges(
            additions: additions,
            deletions: deletions
        )
    }
}

nonisolated extension Collection
where Element == GitLabDiffFile {
    var lineChanges: LineChanges {
        reduce(.zero) {
            $0 + $1.lineChanges
        }
    }
}

nonisolated protocol CommitLoading:
    Sendable
{
    func loadCommitsPage(
        projectID: Int,
        refName: String?,
        path: String?,
        all: Bool,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<Commit>

    func loadCommitsFirstPage(
        projectID: Int,
        refName: String?,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<
                    Commit
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError)

    func loadCommitDiff(
        at route: CommitDiffRoute
    ) async throws(GitLabSessionClientError)
        -> [GitLabDiffFile]

    func loadCommitDiff(
        at route: CommitDiffRoute,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<
                    [GitLabDiffFile]
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError)
}

extension CommitLoading {
    func loadCommitsFirstPage(
        projectID: Int,
        refName: String?,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<
                    Commit
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        let page = try await loadCommitsPage(
            projectID: projectID,
            refName: refName,
            path: nil,
            all: false,
            after: nil
        )
        await onPage(
            GitLabResourcePageEvent(
                page: page,
                source: .network
            )
        )
    }

    func loadCommitDiff(
        at route: CommitDiffRoute,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<
                    [GitLabDiffFile]
                >
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        let files = try await loadCommitDiff(
            at: route
        )
        await onResponse(
            GitLabAPIResponseEvent(
                value: files,
                metadata:
                    GitLabResponseMetadata(),
                source: .network
            )
        )
    }
}
