import Foundation
import os

// MARK: - Value mapping

nonisolated extension Project {
    /// Maps the Bitbucket wire repository onto the neutral view type.
    /// Bitbucket has no numeric id (the id is a stable digest of the
    /// repository UUID), no stars, no issue counter and no archived
    /// state, and `mainbranch` is absent on an empty repository. The
    /// workspace stands in for the namespace.
    init(_ repository: BitbucketRepository) {
        let workspaceSlug = repository.workspace?.slug
            ?? repository.fullName
            .split(separator: "/")
            .first
            .map(String.init)
            ?? repository.fullName

        self.init(
            id: BitbucketStableID.int(forUUID: repository.uuid),
            name: repository.name,
            nameWithNamespace: repository.fullName,
            pathWithNamespace: repository.fullName,
            webURL: repository.htmlURL,
            readmeURL: nil,
            avatarURL: repository.avatarURL,
            starCount: 0,
            lastActivityAt: repository.updatedOn
                ?? repository.createdOn
                ?? Date(timeIntervalSince1970: 0),
            defaultBranch: repository.mainBranchName,
            visibility: repository.isPrivate
                ? .privateAccess
                : .publicAccess,
            namespace: ProjectNamespace(
                id: repository.workspace?.uuid.map {
                    BitbucketStableID.int(forUUID: $0)
                } ?? 0,
                name: repository.workspace?.name ?? workspaceSlug,
                path: workspaceSlug,
                kind: "group",
                fullPath: workspaceSlug
            ),
            issuesAccessLevel: nil,
            mergeRequestsAccessLevel: nil,
            projectDescription: repository.projectDescription,
            openIssuesCount: nil,
            forksCount: nil
        )
    }
}

nonisolated extension ProviderError {
    static func bitbucket(
        _ error: BitbucketRESTClientError
    ) -> Self {
        .api(GitLabAPIError.bitbucket(error))
    }
}

// MARK: - Repository path

/// `workspace/slug` helpers independent of the resolver's lifetime.
nonisolated enum BitbucketRepositoryPath {
    /// Splits `workspace/slug` (extra components are ignored).
    static func components(
        of pathWithNamespace: String
    ) -> (workspace: String, slug: String)? {
        let parts = pathWithNamespace
            .split(separator: "/")
            .map(String.init)
        guard parts.count >= 2 else {
            return nil
        }
        return (parts[0], parts[1])
    }

    /// Extracts `workspace/slug` from a bitbucket.org repository web
    /// URL (`https://bitbucket.org/{workspace}/{slug}[/…]`).
    static func path(from webURL: URL) -> String? {
        guard
            let components = URLComponents(
                url: webURL,
                resolvingAgainstBaseURL: false
            ),
            components.scheme?.lowercased() == "https",
            components.host?.lowercased() == "bitbucket.org"
        else {
            return nil
        }

        let parts = components.path.split(separator: "/")
        guard parts.count >= 2 else {
            return nil
        }
        return "\(parts[0])/\(parts[1])"
    }
}

/// Resolves a `Project.id` (a digest of the repository UUID) back to
/// the `workspace/slug` the REST endpoints need. Bitbucket has no
/// lookup by id, so the map is filled by every list/detail response and,
/// on a cold start (a saved project is opened before any list loaded),
/// restored from the project's web URL.
nonisolated final class BitbucketRepositoryPathResolver: Sendable {
    private let pathsByProjectID =
        OSAllocatedUnfairLock<[Int: String]>(initialState: [:])

    func remember(projectID: Int, fullPath: String) {
        pathsByProjectID.withLock { paths in
            paths[projectID] = fullPath
        }
    }

    func path(projectID: Int) -> String? {
        pathsByProjectID.withLock { paths in
            paths[projectID]
        }
    }

    /// Known path first, else the path parsed from `webURL`, which is
    /// remembered for the next call. `nil` when neither is available.
    func resolve(projectID: Int, webURL: URL?) -> String? {
        if let known = path(projectID: projectID) {
            return known
        }
        guard
            let webURL,
            let restored = BitbucketRepositoryPath.path(from: webURL)
        else {
            return nil
        }
        remember(projectID: projectID, fullPath: restored)
        return restored
    }
}

// MARK: - Workspace cache

/// Slugs of the user's workspaces, loaded once per provider (= per
/// signed-in session): the request budget is 1,000 per hour, and the
/// workspace list rarely changes.
nonisolated final class BitbucketWorkspaceCache: Sendable {
    private let slugs = OSAllocatedUnfairLock<[String]?>(
        initialState: nil
    )

    var cached: [String]? {
        slugs.withLock { $0 }
    }

    func store(_ value: [String]) {
        slugs.withLock { $0 = value }
    }
}

// MARK: - Project loader

nonisolated struct BitbucketProjectLoaderAdapter<
    Transport: GitLabHTTPTransport
>:
    ProjectLoading,
    ProjectResolving,
    Sendable
{
    /// Bitbucket rejects `pagelen` above 100 with HTTP 400.
    private static var pageLength: String { "100" }
    /// Guards a malformed `next` chain; 50 pages of 100 repositories.
    private static var maximumPages: Int { 50 }

    private let client: BitbucketRESTClient<Transport>
    private let resolver: BitbucketRepositoryPathResolver
    private let workspaceCache: BitbucketWorkspaceCache

    init(
        client: BitbucketRESTClient<Transport>,
        resolver: BitbucketRepositoryPathResolver,
        workspaceCache: BitbucketWorkspaceCache
    ) {
        self.client = client
        self.resolver = resolver
        self.workspaceCache = workspaceCache
    }

    /// Bitbucket has no cross-workspace listing: this walks every
    /// workspace of the user, follows `next` to the end and merges the
    /// results newest-first, so the single returned page has no
    /// `nextPageURL`. A workspace that fails (no access, network) is
    /// skipped; the call only throws when nothing could be loaded.
    @concurrent
    func loadProjectsPage(
        for mode: GitLabProjectListMode,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<Project>
    {
        // Bitbucket has no stars; the merged list is never paged.
        guard mode == .recent, nextPageURL == nil else {
            return ResourcePage(items: [], nextPageURL: nil)
        }

        let workspaces: [String]
        do {
            workspaces = try await loadWorkspaceSlugs()
        } catch {
            throw .bitbucket(error)
        }

        var repositories: [BitbucketRepository] = []
        var firstFailure: BitbucketRESTClientError?
        var loadedWorkspaces = 0

        for workspace in workspaces {
            do {
                repositories += try await loadRepositories(
                    workspace: workspace
                )
                loadedWorkspaces += 1
            } catch {
                // Cancellation and an invalid token concern the whole
                // call, not one workspace.
                if error == .cancelled || error == .unauthenticated {
                    throw .bitbucket(error)
                }
                firstFailure = firstFailure ?? error
                // The remaining workspaces would hit the same limit.
                if case .rateLimited = error {
                    break
                }
            }
        }

        if loadedWorkspaces == 0, let firstFailure {
            throw .bitbucket(firstFailure)
        }

        let projects = repositories
            .map(Project.init)
            .sorted {
                $0.lastActivityAt != $1.lastActivityAt
                    ? $0.lastActivityAt > $1.lastActivityAt
                    : $0.pathWithNamespace < $1.pathWithNamespace
            }
        for project in projects {
            resolver.remember(
                projectID: project.id,
                fullPath: project.pathWithNamespace
            )
        }

        return ResourcePage(items: projects, nextPageURL: nil)
    }

    @concurrent
    func loadProject(
        pathWithNamespace: String
    ) async throws(ProviderError) -> Project {
        guard
            let path = BitbucketRepositoryPath.components(
                of: pathWithNamespace
            )
        else {
            throw .api(.notFound)
        }

        do {
            let repository = try await client.send(
                BitbucketRESTRequest<BitbucketRepository>.json(
                    path: "repositories/\(path.workspace)/\(path.slug)"
                )
            )
            let project = Project(repository)
            resolver.remember(
                projectID: project.id,
                fullPath: project.pathWithNamespace
            )
            return project
        } catch {
            throw .bitbucket(error)
        }
    }

    // MARK: Private

    private func loadWorkspaceSlugs() async throws(
        BitbucketRESTClientError
    ) -> [String] {
        if let cached = workspaceCache.cached {
            return cached
        }

        var slugs: [String] = []
        var request = BitbucketRESTRequest<
            BitbucketPage<BitbucketWorkspaceAccess>
        >.json(
            path: "user/workspaces",
            query: [("pagelen", Self.pageLength)]
        )

        for _ in 0..<Self.maximumPages {
            let page = try await client.send(request)
            slugs += page.values.map(\.workspace.slug)
            guard let next = page.next else {
                break
            }
            request = .nextPage(next)
        }

        workspaceCache.store(slugs)
        return slugs
    }

    private func loadRepositories(
        workspace: String
    ) async throws(BitbucketRESTClientError)
        -> [BitbucketRepository]
    {
        var repositories: [BitbucketRepository] = []
        var request = BitbucketRESTRequest<
            BitbucketPage<BitbucketRepository>
        >.json(
            path: "repositories/\(workspace)",
            query: [
                ("sort", "-updated_on"),
                ("pagelen", Self.pageLength),
            ]
        )

        for _ in 0..<Self.maximumPages {
            let page = try await client.send(request)
            repositories += page.values
            guard let next = page.next else {
                break
            }
            request = .nextPage(next)
        }

        return repositories
    }
}
