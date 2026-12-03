import Foundation

// MARK: - Repository loader

/// Tree, file, branches and tags of a Bitbucket repository. Blame and
/// in-repo search do not exist in the Bitbucket REST API and file
/// mutation is outside the read-only horizon: those answer
/// unavailable without a request.
nonisolated struct BitbucketRepositoryLoaderAdapter<
    Transport: HTTPTransport
>:
    RepositoryLoading,
    Sendable
{
    /// The viewing limit `RepositorySourceLoadError.tooLarge`
    /// tells the user about.
    static var maximumFileByteCount: Int { 10 * 1_024 * 1_024 }

    private let client: BitbucketRESTClient<Transport>
    private let resolver: BitbucketRepositoryPathResolver
    private let defaultBranches: BitbucketDefaultBranchCache

    init(
        client: BitbucketRESTClient<Transport>,
        resolver: BitbucketRepositoryPathResolver,
        defaultBranches: BitbucketDefaultBranchCache
    ) {
        self.client = client
        self.resolver = resolver
        self.defaultBranches = defaultBranches
    }

    @concurrent
    func loadTreePage(
        projectID: Int,
        ref: String,
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<RepositoryEntry> {
        let repositoryPath = try repositoryPath(projectID: projectID)

        do {
            let request: BitbucketRESTRequest<
                BitbucketPage<BitbucketSourceEntry>
            >
            if let nextPageURL {
                request = .nextPage(nextPageURL)
            } else {
                request = BitbucketRepositoryEndpoint.tree(
                    repositoryPath: repositoryPath,
                    revision: try await client.sourceRevision(
                        repositoryPath: repositoryPath,
                        ref: ref
                    ),
                    path: path
                )
            }
            let page = try await client.send(request)

            // Directories first, like the other providers. Bitbucket
            // pages cannot be sorted across pages, so this orders
            // within the page.
            return ResourcePage(
                items: page.values
                    .map(RepositoryEntry.init)
                    .sorted {
                        ($0.sortPriority, $0.name)
                            < ($1.sortPriority, $1.name)
                    },
                nextPageURL: page.next
            )
        } catch {
            throw .bitbucket(error)
        }
    }

    @concurrent
    func loadBranchesPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<RepositoryBranch> {
        let repositoryPath = try repositoryPath(projectID: projectID)

        do {
            let defaultBranchName = try await defaultBranches.name(
                repositoryPath: repositoryPath,
                client: client
            )
            let request: BitbucketRESTRequest<
                BitbucketPage<BitbucketBranch>
            >
            if let nextPageURL {
                request = .nextPage(nextPageURL)
            } else {
                request = BitbucketRepositoryEndpoint.branches(
                    repositoryPath: repositoryPath,
                    search: search
                )
            }
            let page = try await client.send(request)

            return ResourcePage(
                items: page.values.map {
                    RepositoryBranch(
                        $0,
                        repositoryPath: repositoryPath,
                        defaultBranchName: defaultBranchName
                    )
                },
                nextPageURL: page.next
            )
        } catch {
            throw .bitbucket(error)
        }
    }

    @concurrent
    func loadBranch(
        projectID: Int,
        name: String
    ) async throws(ProviderError) -> RepositoryBranch {
        let repositoryPath = try repositoryPath(projectID: projectID)

        do {
            let defaultBranchName = try await defaultBranches.name(
                repositoryPath: repositoryPath,
                client: client
            )
            let branch = try await client.send(
                BitbucketRepositoryEndpoint.branch(
                    repositoryPath: repositoryPath,
                    name: name
                )
            )
            return RepositoryBranch(
                branch,
                repositoryPath: repositoryPath,
                defaultBranchName: defaultBranchName
            )
        } catch {
            throw .bitbucket(error)
        }
    }

    @concurrent
    func loadTagsPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<RepositoryTag> {
        let repositoryPath = try repositoryPath(projectID: projectID)

        do {
            let request: BitbucketRESTRequest<
                BitbucketPage<BitbucketTag>
            >
            if let nextPageURL {
                request = .nextPage(nextPageURL)
            } else {
                request = BitbucketRepositoryEndpoint.tags(
                    repositoryPath: repositoryPath
                )
            }
            let page = try await client.send(request)

            return ResourcePage(
                items: page.values.map(RepositoryTag.init),
                nextPageURL: page.next
            )
        } catch {
            throw .bitbucket(error)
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
        throw BitbucketUnavailableService.unavailable()
    }

    @concurrent
    func loadBlame(
        projectID: Int,
        ref: String,
        path: String
    ) async throws(ProviderError) -> [BlameRange] {
        throw BitbucketUnavailableService.unavailable()
    }

    /// Probes `?format=meta` first, so a binary, LFS or oversized file
    /// is never downloaded.
    @concurrent
    func loadSource(
        at route: RepositoryFileRoute
    ) async throws(RepositorySourceLoadError)
        -> SourceDocument
    {
        guard
            let repositoryPath = resolver.resolve(
                projectID: route.projectID,
                webURL: route.projectWebURL
            )
        else {
            throw .session(BitbucketUnavailableService.unavailable())
        }

        let meta: BitbucketSourceEntry
        let revision: String
        do {
            revision = try await client.sourceRevision(
                repositoryPath: repositoryPath,
                ref: route.ref
            )
            meta = try await client.send(
                BitbucketRepositoryEndpoint.fileMeta(
                    repositoryPath: repositoryPath,
                    revision: revision,
                    path: route.path
                )
            )
        } catch {
            throw Self.sourceError(error)
        }

        if let rejection = Self.rejection(for: meta) {
            throw rejection
        }

        let body: Data
        do {
            body = try await client.send(
                BitbucketRepositoryEndpoint.fileRaw(
                    repositoryPath: repositoryPath,
                    revision: revision,
                    path: route.path
                )
            )
        } catch {
            throw Self.sourceError(error)
        }
        guard body.count <= Self.maximumFileByteCount else {
            throw .tooLarge
        }

        do {
            return try SourceDocument.decode(
                body,
                fileName: route.fileName
            )
        } catch let error as RepositorySourceLoadError {
            throw error
        } catch {
            throw .binary
        }
    }

    @concurrent
    func deleteFile(
        projectID: Int,
        ref: String,
        path: String,
        commitMessage: String
    ) async throws(ProviderError) -> RepositoryFileCommitResponse {
        throw .api(.forbidden)
    }

    /// Why a file must not be downloaded, decided from its metadata.
    /// An LFS file's content lives on Atlassian media storage, so it
    /// gets the same "not plain text" placeholder as a binary one.
    static func rejection(
        for meta: BitbucketSourceEntry
    ) -> RepositorySourceLoadError? {
        if meta.attributes.contains("lfs")
            || meta.attributes.contains("binary")
        {
            return .binary
        }
        if let size = meta.size, size > maximumFileByteCount {
            return .tooLarge
        }
        if let mimetype = meta.mimetype?.lowercased(),
            ["image/", "audio/", "video/"].contains(
                where: mimetype.hasPrefix
            ),
            mimetype != "image/svg+xml"
        {
            return .binary
        }
        return nil
    }

    private func repositoryPath(
        projectID: Int
    ) throws(ProviderError) -> String {
        guard
            let path = resolver.path(projectID: projectID)
        else {
            throw BitbucketUnavailableService.unavailable()
        }
        return path
    }

    private static func sourceError(
        _ error: BitbucketRESTClientError
    ) -> RepositorySourceLoadError {
        error == .cancelled ? .cancelled : .session(.bitbucket(error))
    }
}

// MARK: - Commit loader

/// Branch history of a Bitbucket repository. Commit diffs belong to a
/// later vertical and stay unavailable.
nonisolated struct BitbucketCommitLoaderAdapter<
    Transport: HTTPTransport
>:
    CommitLoading,
    Sendable
{
    private let client: BitbucketRESTClient<Transport>
    private let resolver: BitbucketRepositoryPathResolver
    private let defaultBranches: BitbucketDefaultBranchCache

    init(
        client: BitbucketRESTClient<Transport>,
        resolver: BitbucketRepositoryPathResolver,
        defaultBranches: BitbucketDefaultBranchCache
    ) {
        self.client = client
        self.resolver = resolver
        self.defaultBranches = defaultBranches
    }

    /// `commits/{branch}`: without a revision Bitbucket mixes every
    /// branch, so a missing `refName` falls back to the default
    /// branch. Only `all: true` asks for the mixed history.
    @concurrent
    func loadCommitsPage(
        projectID: Int,
        refName: String?,
        path: String?,
        all: Bool,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<Commit> {
        guard
            let repositoryPath = resolver.path(projectID: projectID)
        else {
            throw BitbucketUnavailableService.unavailable()
        }

        do {
            let request: BitbucketRESTRequest<
                BitbucketPage<BitbucketCommit>
            >
            if let nextPageURL {
                request = .nextPage(nextPageURL)
            } else {
                var ref = refName
                if ref == nil, !all {
                    ref = try await defaultBranches.name(
                        repositoryPath: repositoryPath,
                        client: client
                    )
                }
                request = BitbucketRepositoryEndpoint.commits(
                    repositoryPath: repositoryPath,
                    ref: ref,
                    path: path
                )
            }
            let page = try await client.send(request)

            return ResourcePage(
                items: page.values.map(Commit.init),
                nextPageURL: page.next
            )
        } catch {
            throw .bitbucket(error)
        }
    }

    @concurrent
    func loadCommitDiff(
        at route: CommitDiffRoute
    ) async throws(ProviderError) -> [DiffFile] {
        throw BitbucketUnavailableService.unavailable()
    }
}
