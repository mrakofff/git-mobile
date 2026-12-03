import Foundation
import os

// MARK: - Value mappings

/// Percent-encodes a single REST v3 path component (owner/repo
/// names, branch names, file paths). Slashes stay literal because
/// callers build multi-component paths from already-split parts.
nonisolated func gitHubEscapedPathComponent(
    _ component: String
) -> String {
    component.addingPercentEncoding(
        withAllowedCharacters:
            .urlPathAllowed.subtracting([
                "/", "?", "#", "%"
            ])
    ) ?? component
}

nonisolated extension Project {
    /// Maps the GitHub wire repository onto the neutral view type.
    /// GitHub has no namespaces: the owner login stands in for one
    /// (kind is synthesized — GitHub organizations behave like
    /// user-owned groups for the spike's UI purposes).
    init(_ repository: GitHubRepository) {
        self.init(
            id: repository.id,
            name: repository.name,
            nameWithNamespace: repository.fullName,
            pathWithNamespace: repository.fullName,
            webURL: repository.htmlURL,
            readmeURL: nil,
            avatarURL: repository.owner.avatarURL,
            starCount: repository.starCount,
            // pushed_at is the freshest timestamp GitHub exposes in
            // the repo payload; updated_at only moves on metadata
            // changes, so prefer pushed_at and fall back down.
            lastActivityAt: repository.pushedAt
                ?? repository.updatedAt
                ?? Date(timeIntervalSince1970: 0),
            defaultBranch: repository.defaultBranch,
            visibility: repository.isPrivate
                ? .privateAccess
                : .publicAccess,
            namespace: ProjectNamespace(
                id: repository.owner.id,
                name: repository.owner.login,
                path: repository.owner.login,
                kind: "User",
                fullPath: repository.owner.login
            ),
            // Issues switched off on the repository -> "Off" tile.
            issuesAccessLevel: repository.hasIssues == false
                ? .disabled
                : nil,
            mergeRequestsAccessLevel: nil,
            projectDescription: repository.projectDescription,
            // `open_issues_count` includes pull requests: the
            // overview counts real issues through search instead.
            openIssuesCount: nil,
            forksCount: nil
        )
    }
}

nonisolated extension Commit {
    /// Maps the GitHub wire commit onto the neutral view type.
    init(_ commit: GitHubCommit) {
        self.init(
            id: commit.sha,
            shortID: String(commit.sha.prefix(8)),
            title: commit.title,
            authorName: commit.authorName,
            authorEmail: commit.authorEmail,
            authoredDate: commit.authorDate,
            committerName: commit.committerName,
            committerEmail: commit.committerEmail,
            committedDate: commit.committerDate,
            message: commit.message,
            parentIDs: commit.parentSHAs,
            webURL: commit.htmlURL
        )
    }
}

nonisolated extension RepositoryEntry {
    /// Maps the GitHub contents entry onto the neutral view type.
    init(_ entry: GitHubContentEntry) {
        self.init(
            id: entry.sha,
            name: entry.name,
            type: RepositoryEntryType(
                githubType: entry.type
            ),
            path: entry.path,
            mode: entry.mode
        )
    }
}

private nonisolated enum RepositoryEntryTypeMapping {
    static func into(
        githubType: String
    ) -> RepositoryEntryType {
        switch githubType {
        case "dir": .tree
        case "file": .blob
        case "submodule": .commit
        case let value: .unknown(value)
        }
    }
}

private nonisolated extension RepositoryEntryType {
    init(githubType: String) {
        self = RepositoryEntryTypeMapping.into(
            githubType: githubType
        )
    }
}

nonisolated extension RepositoryBranch {
    /// Maps the GitHub wire branch onto the neutral view type.
    /// Spike gap: GitHub does not flag the default branch in the
    /// branch list, and the list payload has no web URL.
    init(_ branch: GitHubBranch) {
        self.init(
            name: branch.name,
            isDefault: false,
            isProtected: branch.isProtected,
            webURL: nil
        )
    }
}

nonisolated extension RepositoryTag {
    /// Maps the GitHub wire tag onto the neutral view type. The tag
    /// list endpoint carries no message and no commit date (annotated
    /// tag messages would need a per-tag fetch).
    init(_ tag: GitHubTag) {
        self.init(
            name: tag.name,
            message: nil,
            commitID: tag.commitSHA,
            commitDate: nil
        )
    }
}

// MARK: - Error mapping

/// SPIKE: maps unexpected (non-REST) failure modes — JSON decoding of
/// wire payloads, URL building — into the session error the neutral
/// protocol signatures speak.
nonisolated private func mapGitHubAPIError(
    _ error: any Error
) -> GitLabAPIError {
    if let restError = error as? GitHubRESTClientError {
        return .github(restError)
    }
    return .transport
}

nonisolated extension ProviderError {
    /// Maps a GitHub REST failure into the session error the
    /// neutral protocol signatures use.
    static func github(
        _ error: GitHubRESTClientError
    ) -> Self {
        .api(GitLabAPIError.github(error))
    }
}

nonisolated extension GitLabAPIError {
    static func github(
        _ error: GitHubRESTClientError
    ) -> Self {
        switch error {
        case let .invalidRequest(detail):
            .invalidRequest(.invalidGitHubRequest(detail))
        case .unauthenticated:
            .unauthenticated
        case .forbidden:
            .forbidden
        case .notFound:
            .notFound
        case let .rateLimited(retryAfterSeconds):
            .rateLimited(retryAfterSeconds: retryAfterSeconds)
        case let .http(statusCode) where statusCode >= 500:
            .server(statusCode: statusCode)
        // Conflict / unprocessable: the request itself was refused
        // (e.g. cancelling a finished run), so nothing was applied.
        case let .http(statusCode)
        where statusCode == 409 || statusCode == 422:
            .validation(statusCode: statusCode)
        case let .http(statusCode):
            .http(statusCode: statusCode)
        case let .connectivity(code):
            .connectivity(code)
        case .cancelled:
            .cancelled
        case .invalidResponse:
            .invalidResponse
        case .decoding:
            .decoding
        case .transport:
            .transport
        }
    }
}

nonisolated extension GitLabRequestConstructionError {
    /// Spike shim: GitHub validation failures surface through the
    /// GitLab construction-error case until errors are neutralized.
    static func invalidGitHubRequest(
        _ detail: String
    ) -> Self {
        .invalidPathComponent(detail)
    }
}

// MARK: - Pagination URL trust

nonisolated enum GitHubPagination {
    /// Validates a GitHub Link-header pagination URL against the
    /// session's API base URL and returns the relative request path
    /// (`GitHubRESTRequest` expects a path, not an absolute URL).
    static func validatedRelativePath(
        _ nextPageURL: URL?,
        apiBaseURL: URL
    ) throws(ProviderError) -> String? {
        guard let nextPageURL else {
            return nil
        }

        guard
            let baseURLComponents = URLComponents(
                url: apiBaseURL,
                resolvingAgainstBaseURL: false
            ),
            let nextComponents = URLComponents(
                url: nextPageURL,
                resolvingAgainstBaseURL: false
            ),
            nextComponents.scheme?.lowercased()
                == baseURLComponents.scheme?.lowercased(),
            nextComponents.host?.lowercased()
                == baseURLComponents.host?.lowercased(),
            (nextComponents.port ?? 443)
                == (baseURLComponents.port ?? 443)
        else {
            throw .api(.invalidRequest(.untrustedPaginationURL))
        }

        let basePath = baseURLComponents.path
        var path = nextComponents.path
        if path.hasPrefix(basePath), basePath != "/" {
            path.removeFirst(basePath.count)
        }
        while path.hasPrefix("/") {
            path.removeFirst()
        }

        if
            let query = nextComponents.percentEncodedQuery,
            !query.isEmpty
        {
            return "\(path)?\(query)"
        }
        return path
    }
}

// MARK: - Path resolver

/// Resolves a GitHub numeric repository id (`Project.id`) back to the
/// `owner/name` path the REST v3 endpoints need. GitHub's numeric id
/// only resolves through `/repositories/{id}`, so results are cached
/// and every list/detail response feeds `remember` to avoid the
/// round-trip when the path is already known.
/// Minimal shape of the numeric-id lookup endpoint
/// (`GET /repositories/{id}`).
nonisolated struct GitHubResolvedRepository: Decodable, Sendable {
    let fullName: String

    private enum CodingKeys: String, CodingKey {
        case fullName = "full_name"
    }
}

nonisolated struct GitHubRepositoryPathState: Sendable {
    var pathsByRepositoryID: [Int: String] = [:]
    /// Reverse direction for the search payloads, which answer no
    /// repository id (Owner/name only).
    var repositoryIDsByPath: [String: Int] = [:]
}

nonisolated final class GitHubRepositoryPathResolver<
    Transport: GitLabHTTPTransport
>: Sendable {
    private let client: GitHubRESTClient<Transport>
    private let state =
        OSAllocatedUnfairLock<
            GitHubRepositoryPathState
        >(initialState: GitHubRepositoryPathState())

    init(
        client: GitHubRESTClient<Transport>
    ) {
        self.client = client
    }

    func remember(
        repositoryID: Int,
        fullPath: String
    ) {
        state.withLock { repositoryPaths in
            repositoryPaths.pathsByRepositoryID[repositoryID] =
                fullPath
            repositoryPaths.repositoryIDsByPath[fullPath] =
                repositoryID
        }
    }

    /// Reverse of `resolve`: the search API identifies repositories
    /// by `owner/name` and no id; returns nil until some response
    /// (project load, repository list) carried both for the path.
    func repositoryID(
        fullPath: String
    ) -> Int? {
        state.withLock { repositoryPaths in
            repositoryPaths.repositoryIDsByPath[fullPath]
        }
    }

    @concurrent
    func resolve(
        repositoryID: Int
    ) async throws(ProviderError) -> String {
        if let known = state.withLock({ repositoryPaths in
            repositoryPaths.pathsByRepositoryID[repositoryID]
        }) {
            return known
        }

        do {
            let repository = try await client.send(
                GitHubRESTRequest<GitHubResolvedRepository>.json(
                    path: "repositories/\(repositoryID)"
                )
            )
            remember(
                repositoryID: repositoryID,
                fullPath: repository.fullName
            )
            return repository.fullName
        } catch {
            throw .github(error)
        }
    }
}

/// Repositories namespace helpers independent of the transport
/// generic (unqualified references to static members of a generic
/// type cannot infer the generic parameter).
nonisolated enum GitHubRepositoryPath {
    /// Extracts `owner/name` from a github.com repository web URL.
    static func ownerPath(
        from projectWebURL: URL
    ) -> String? {
        let siteComponents = URLComponents(
            url: projectWebURL,
            resolvingAgainstBaseURL: false
        )
        let pathComponents = siteComponents?.path
            .split(separator: "/") ?? []
        guard pathComponents.count >= 2 else {
            return nil
        }
        return [
            String(pathComponents[0]),
            String(pathComponents[1]),
        ]
        .joined(separator: "/")
    }
}

// MARK: - Commit detail

/// `GET /repos/{owner}/{repo}/commits/{sha}` single-commit response,
/// reduced to the `files` array the diff view needs.
nonisolated struct GitHubCommitDetail: Decodable, Sendable {
    struct File: Decodable, Sendable {
        let filename: String
        let previousFilename: String?
        let status: String
        let patch: String?

        private enum CodingKeys: String, CodingKey {
            case filename
            case previousFilename = "previous_filename"
            case status
            case patch
        }
    }

    let files: [File]
}

// MARK: - Project loader

nonisolated struct GitHubProjectLoaderAdapter<
    Transport: GitLabHTTPTransport
>:
    ProjectLoading,
    ProjectResolving,
    Sendable
{
    private let client: GitHubRESTClient<Transport>
    private let apiBaseURL: URL
    private let resolver: GitHubRepositoryPathResolver<Transport>

    init(
        client: GitHubRESTClient<Transport>,
        apiBaseURL: URL,
        resolver: GitHubRepositoryPathResolver<Transport>
    ) {
        self.client = client
        self.apiBaseURL = apiBaseURL
        self.resolver = resolver
    }

    private func loadRepositoriesPage(
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<Project>
    {
        let response: GitHubRawRESTResponse

        do {
            if
                let relativePath = try GitHubPagination
                    .validatedRelativePath(
                        nextPageURL,
                        apiBaseURL: apiBaseURL
                    )
            {
                response = try await client.sendRaw(
                    GitHubRESTRequest<[GitHubRepository]>.json(
                        path: relativePath
                    )
                )
            } else {
                response = try await client.sendRaw(
                    GitHubRESTRequest<[GitHubRepository]>.json(
                        path: path,
                        query: [
                            ("per_page", "30")
                        ]
                    )
                )
            }
        } catch {
            throw .api(mapGitHubAPIError(error))
        }

        let repositories: [GitHubRepository]
        do {
            repositories = try JSONDecoder
                .withGitHubDates()
                .decode(
                    [GitHubRepository].self,
                    from: response.body
                )
        } catch {
            throw .api(.decoding)
        }

        for repository in repositories {
            resolver.remember(
                repositoryID: repository.id,
                fullPath: repository.fullName
            )
        }

        return ResourcePage(
            items: repositories.map(Project.init),
            nextPageURL: response.nextPageURL
        )
    }

    @concurrent
    func loadProjectsPage(
        for mode: GitLabProjectListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<Project>
    {
        switch mode {
        case .recent:
            try await loadRepositoriesPage(
                path: "user/repos",
                after: nextPageURL
            )
        case .starred:
            try await loadRepositoriesPage(
                path: "user/starred",
                after: nextPageURL
            )
        }
    }

    @concurrent
    func loadProject(
        pathWithNamespace: String
    ) async throws(ProviderError) -> Project {
        do {
            let repository = try await client.send(
                GitHubRESTRequest<GitHubRepository>.json(
                    path: "repos/\(pathWithNamespace)"
                        .split(separator: "/")
                        .map {
                            gitHubEscapedPathComponent(
                                String($0)
                            )
                        }
                        .joined(separator: "/")
                )
            )
            await resolver.remember(
                repositoryID: repository.id,
                fullPath: repository.fullName
            )
            return Project(repository)
        } catch {
            throw .github(error)
        }
    }
}

nonisolated extension JSONDecoder {
    static func withGitHubDates() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy =
            .customGitHubISO8601
        return decoder
    }
}

// MARK: - Commit loader

nonisolated struct GitHubCommitLoaderAdapter<
    Transport: GitLabHTTPTransport
>:
    CommitLoading,
    Sendable
{
    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>
    ) {
        self.client = client
        self.resolver = resolver
    }

    @concurrent
    func loadCommitsPage(
        projectID: Int,
        refName: String?,
        path: String?,
        all: Bool,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<Commit>
    {
        let fullPath = try await resolver.resolve(
            repositoryID: projectID
        )

        var query: [(key: String, value: String)] = [
            ("per_page", "30")
        ]
        if let refName {
            query.append(("sha", refName))
        }
        if let path {
            query.append(("path", path))
        }
        // The `all` flag (include commits from all refs) has no
        // GitHub list equivalent; ignored for the spike.

        let page: (repositories: [GitHubCommit], nextPageURL: URL?)

        do {
            if
                let relativePath = try GitHubPagination
                    .validatedRelativePath(
                        nextPageURL,
                        apiBaseURL: client.apiBaseURL
                    )
            {
                let response = try await client.sendRaw(
                    GitHubRESTRequest<[GitHubCommit]>.json(
                        path: relativePath
                    )
                )
                let commits = try JSONDecoder
                    .withGitHubDates()
                    .decode(
                        [GitHubCommit].self,
                        from: response.body
                    )
                page = (commits, response.nextPageURL)
            } else {
                let repositories = try await client.send(
                    GitHubRESTRequest<[GitHubCommit]>.json(
                        path: "repos/\(fullPath)/commits",
                        query: query
                    )
                )
                page = (repositories, nil)
            }
        } catch {
            throw .api(mapGitHubAPIError(error))
        }

        let commits = page.repositories
        return ResourcePage(
            items: commits.map(Commit.init),
            nextPageURL: page.nextPageURL
        )
    }

    @concurrent
    func loadCommitDiff(
        at route: CommitDiffRoute
    ) async throws(ProviderError)
        -> [GitLabDiffFile]
    {
        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )

        let detail: GitHubCommitDetail

        do {
            detail = try await client.send(
                GitHubRESTRequest<GitHubCommitDetail>.json(
                    path: "repos/\(fullPath)/commits/\(route.commitSHA)"
                )
            )
        } catch {
            throw .github(error)
        }

        return detail.files.map(Self.diffFile)
    }

    private static func diffFile(
        from file: GitHubCommitDetail.File
    ) -> GitLabDiffFile {
        let isNewFile = file.status == "added"
        let isDeletedFile = file.status == "removed"
        let isRenamedFile = file.status == "renamed"
            || file.status == "changed"
        return GitLabDiffFile(
            oldPath: file.previousFilename ?? file.filename,
            newPath: file.filename,
            diff: file.patch ?? "",
            isNewFile: isNewFile,
            isRenamedFile: isRenamedFile,
            isDeletedFile: isDeletedFile,
            isTooLarge: file.patch == nil && !isNewFile
        )
    }
}

// MARK: - Repository loader

nonisolated struct GitHubRepositoryLoaderAdapter<
    Transport: GitLabHTTPTransport
>:
    RepositoryLoading,
    Sendable
{
    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>
    ) {
        self.client = client
        self.resolver = resolver
    }

    @concurrent
    func loadTreePage(
        projectID: Int,
        ref: String,
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<RepositoryEntry>
    {
        let fullPath = try await resolver.resolve(
            repositoryID: projectID
        )

        // GitHub paginates directory listings poorly through
        // contents; the spike returns one page per directory, and
        // `after` is ignored (contents lists are single-shot).
        let entries: [GitHubContentEntry]

        do {
            // The repository root is `/contents` with no trailing
            // path; omitting it would hit the repository object.
            let pathComponent = path.isEmpty
                ? "/contents"
                : "/contents/"
                    + path.split(separator: "/")
                    .map {
                        gitHubEscapedPathComponent(
                            String($0)
                        )
                    }
                    .joined(separator: "/")
            let response = try await client.sendRaw(
                GitHubRESTRequest<[GitHubContentEntry]>.json(
                    path: [
                        "repos",
                        fullPath.split(separator: "/").map {
                            gitHubEscapedPathComponent(
                                String($0)
                            )
                        }.joined(separator: "/"),
                    ].joined(separator: "/")
                    + pathComponent,
                    query: [("ref", ref)]
                )
            )
            entries = try JSONDecoder
                .withGitHubDates()
                .decode(
                    [GitHubContentEntry].self,
                    from: response.body
                )
        } catch {
            throw .api(mapGitHubAPIError(error))
        }

        return ResourcePage(
            items: entries
                .map(RepositoryEntry.init)
                .sorted {
                    ($0.sortPriority, $0.name)
                        < ($1.sortPriority, $1.name)
                },
            nextPageURL: nil
        )
    }

    @concurrent
    func loadBranchesPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<RepositoryBranch>
    {
        // Spike gap: the branch list endpoint has no server-side
        // search or pagination in scope — one page of 100.
        let fullPath = try await resolver.resolve(
            repositoryID: projectID
        )
        do {
            let branches = try await client.send(
                GitHubRESTRequest<[GitHubBranch]>.json(
                    path: "repos/\(fullPath)/branches",
                    query: [("per_page", "100")]
                )
            )
            return ResourcePage(
                items: branches.map(RepositoryBranch.init),
                nextPageURL: nil
            )
        } catch {
            throw .github(error)
        }
    }

    @concurrent
    func loadBranch(
        projectID: Int,
        name: String
    ) async throws(ProviderError)
        -> RepositoryBranch
    {
        let fullPath = try await resolver.resolve(
            repositoryID: projectID
        )
        do {
            let branch = try await client.send(
                GitHubRESTRequest<GitHubBranch>.json(
                    path: [
                        "repos",
                        fullPath.split(separator: "/").map {
                            gitHubEscapedPathComponent(
                                String($0)
                            )
                        }.joined(separator: "/"),
                        "branches",
                        // Branch names can contain slashes; the
                        // branch endpoint accepts them as one path
                        // segment, so escape everything but let the
                        // whole name ride as a single component.
                        gitHubEscapedPathComponent(name),
                    ].joined(separator: "/")
                )
            )
            return RepositoryBranch(branch)
        } catch {
            throw .github(error)
        }
    }

    @concurrent
    func loadTagsPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<RepositoryTag>
    {
        let fullPath = try await resolver.resolve(
            repositoryID: projectID
        )
        do {
            let tags = try await client.send(
                GitHubRESTRequest<[GitHubTag]>.json(
                    path: "repos/\(fullPath)/tags",
                    query: [("per_page", "100")]
                )
            )
            return ResourcePage(
                items: tags.map(RepositoryTag.init),
                nextPageURL: nil
            )
        } catch {
            throw .github(error)
        }
    }

    @concurrent
    func loadSearchPage(
        projectID: Int,
        ref: String,
        query: String,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<RepositorySearchResult>
    {
        // SPIKE: in-repo code search is a dedicated REST endpoint
        // with its own auth/preview requirements; not in the
        // read-only horizon.
        throw .api(.notFound)
    }

    @concurrent
    func loadBlame(
        projectID: Int,
        ref: String,
        path: String
    ) async throws(ProviderError)
        -> [BlameRange]
    {
        // SPIKE: GitHub has no blame in REST or GraphQL; the UI
        // hides the entry point for GitHub sessions.
        throw .api(.notFound)
    }

    @concurrent
    func loadSource(
        at route: RepositoryFileRoute
    ) async throws(GitLabRepositorySourceLoadError)
        -> GitLabSourceDocument
    {
        let fullPath: String
        do {
            fullPath = try await resolveRepositoryPath(
                for: route
            )
        } catch {
            throw .session(error)
        }

        do {
            let response = try await client.sendRaw(
                GitHubRESTRequest<Data>(
                    path: [
                        "repos",
                        fullPath.split(separator: "/").map {
                            gitHubEscapedPathComponent(
                                String($0)
                            )
                        }.joined(separator: "/"),
                        "contents",
                    ].joined(separator: "/")
                    + route.path.split(separator: "/")
                        .map {
                            gitHubEscapedPathComponent(
                                String($0)
                            )
                        }
                        .map { "/" + $0 }
                        .joined(),
                    query: [("ref", route.ref)],
                    acceptHeader: "application/vnd.github.raw"
                ) { body in
                    body
                }
            )
            return try GitLabSourceDocument.decode(
                response.body,
                fileName: route.fileName
            )
        } catch let error as GitLabRepositorySourceLoadError {
            throw error
        } catch {
            throw .session(
                .api(mapGitHubAPIError(error))
            )
        }
    }

    private func resolveRepositoryPath(
        for route: RepositoryFileRoute
    ) async throws(ProviderError) -> String {
        // projectWebURL carries owner/name; fall back to the id
        // resolver when the route came from a stale session.
        if
            let projectWebURL = route.projectWebURL.flatMap({
                GitHubRepositoryPath.ownerPath(
                    from: $0
                )
            }),
            !projectWebURL.isEmpty
        {
            return projectWebURL
        }
        return try await resolver.resolve(
            repositoryID: route.projectID
        )
    }


    @concurrent
    func deleteFile(
        projectID: Int,
        ref: String,
        path: String,
        commitMessage: String
    ) async throws(ProviderError)
        -> RepositoryFileCommitResponse
    {
        // SPIKE: file mutation is out of the read-only horizon.
        throw .api(.forbidden)
    }
}
