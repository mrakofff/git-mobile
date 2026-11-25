import Foundation

nonisolated extension Project {
    /// Maps the provider's wire DTO onto the neutral view type.
    init(_ project: GitLabProject) {
        self.init(
            id: project.id,
            name: project.name,
            nameWithNamespace:
                project.nameWithNamespace,
            pathWithNamespace:
                project.pathWithNamespace,
            webURL: project.webURL,
            readmeURL: project.readmeURL,
            avatarURL: project.avatarURL,
            starCount: project.starCount,
            lastActivityAt: project.lastActivityAt,
            defaultBranch: project.defaultBranch,
            visibility: project.visibility,
            namespace: project.namespace,
            issuesAccessLevel:
                project.issuesAccessLevel,
            mergeRequestsAccessLevel:
                project.mergeRequestsAccessLevel,
            projectDescription:
                project.projectDescription,
            openIssuesCount:
                project.openIssuesCount,
            forksCount: project.forksCount,
            owner: project.owner?.summary
        )
    }
}

nonisolated extension GitLabProject {
    /// Maps the neutral view type back onto the wire DTO so
    /// Live GitLab services keep working with their own shape.
    init(_ project: Project) {
        self.init(
            id: project.id,
            name: project.name,
            nameWithNamespace:
                project.nameWithNamespace,
            pathWithNamespace:
                project.pathWithNamespace,
            webURL: project.webURL,
            readmeURL: project.readmeURL,
            avatarURL: project.avatarURL,
            starCount: project.starCount,
            lastActivityAt: project.lastActivityAt,
            defaultBranch: project.defaultBranch,
            visibility: project.visibility,
            namespace: project.namespace,
            issuesAccessLevel:
                project.issuesAccessLevel,
            mergeRequestsAccessLevel:
                project.mergeRequestsAccessLevel,
            projectDescription:
                project.projectDescription,
            openIssuesCount:
                project.openIssuesCount,
            forksCount: project.forksCount,
            owner: project.owner.map {
                GitLabAPIUser(
                    id: $0.id,
                    username: $0.username,
                    name: $0.name,
                    avatarURL: $0.avatarURL,
                    webURL: nil
                )
            }
        )
    }
}

nonisolated extension Commit {
    /// Maps the provider's wire DTO onto the neutral view type.
    init(_ commit: GitLabCommit) {
        self.init(
            id: commit.id,
            shortID: commit.shortID,
            title: commit.title,
            authorName: commit.authorName,
            authorEmail: commit.authorEmail,
            authoredDate: commit.authoredDate,
            committerName: commit.committerName,
            committerEmail: commit.committerEmail,
            committedDate: commit.committedDate,
            message: commit.message,
            parentIDs: commit.parentIDs,
            webURL: commit.webURL
        )
    }
}

nonisolated extension GitLabCommit {
    /// Maps the neutral view type back onto the wire DTO.
    init(_ commit: Commit) {
        self.init(
            id: commit.id,
            shortID: commit.shortID,
            title: commit.title,
            authorName: commit.authorName,
            authorEmail: commit.authorEmail,
            authoredDate: commit.authoredDate,
            committerName: commit.committerName,
            committerEmail: commit.committerEmail,
            committedDate: commit.committedDate,
            message: commit.message,
            parentIDs: commit.parentIDs,
            webURL: commit.webURL
        )
    }
}

nonisolated extension RepositoryEntry {
    /// Maps the provider's wire DTO onto the neutral view type.
    init(_ entry: GitLabRepositoryEntry) {
        self.init(
            id: entry.id,
            name: entry.name,
            type: RepositoryEntryType(
                wireType: entry.type
            ),
            path: entry.path,
            mode: entry.mode
        )
    }
}

nonisolated extension GitLabRepositoryEntry {
    /// Maps the neutral view type back onto the wire DTO.
    init(_ entry: RepositoryEntry) {
        self.init(
            id: entry.id,
            name: entry.name,
            type: GitLabRepositoryEntryType(
                neutralType: entry.type
            ),
            path: entry.path,
            mode: entry.mode
        )
    }
}

private nonisolated enum RepositoryEntryTypeMapping {
    static func into(
        _ type: GitLabRepositoryEntryType
    ) -> RepositoryEntryType {
        switch type {
        case .tree: .tree
        case .blob: .blob
        case .commit: .commit
        case let .unknown(value): .unknown(value)
        }
    }

    static func out(
        _ type: RepositoryEntryType
    ) -> GitLabRepositoryEntryType {
        switch type {
        case .tree: .tree
        case .blob: .blob
        case .commit: .commit
        case let .unknown(value): .unknown(value)
        }
    }
}

private nonisolated extension RepositoryEntryType {
    init(wireType: GitLabRepositoryEntryType) {
        self = RepositoryEntryTypeMapping.into(wireType)
    }
}

private nonisolated extension GitLabRepositoryEntryType {
    init(neutralType: RepositoryEntryType) {
        self = RepositoryEntryTypeMapping.out(
            neutralType
        )
    }
}

nonisolated extension RepositoryBranch {
    /// Maps the provider's wire DTO onto the neutral view type.
    init(_ branch: GitLabRepositoryBranch) {
        self.init(
            name: branch.name,
            isDefault: branch.isDefault,
            isProtected: branch.isProtected,
            webURL: branch.webURL
        )
    }
}

nonisolated extension RepositoryTag {
    /// Maps the provider's wire DTO onto the neutral view type.
    init(_ tag: GitLabRepositoryTag) {
        self.init(
            name: tag.name,
            message: tag.message,
            commitID: tag.commitID,
            commitDate: tag.commitDate
        )
    }
}

nonisolated extension RepositorySearchResult {
    /// Maps the provider's wire DTO onto the neutral view type.
    init(_ result: GitLabRepositorySearchResult) {
        self.init(
            blobID: result.blobID,
            path: result.path,
            filename: result.filename,
            ref: result.ref,
            startLine: result.startLine,
            projectID: result.projectID
        )
    }
}

nonisolated extension BlameRange {
    /// Maps the provider's wire DTO onto the neutral view type.
    /// The wire blame decodes its commit as a wire DTO, so the
    /// mapping re-decodes through the shared `Commit` shape.
    init(_ range: GitLabBlameRange) {
        self.commit = Commit(range.commit)
        self.lines = range.lines
    }
}

nonisolated extension CommitDiffRoute {
    /// Maps the neutral route onto the wire route used by the
    /// Live commit loader.
    var wireRoute: GitLabCommitDiffRoute {
        GitLabCommitDiffRoute(
            projectID: projectID,
            commitSHA: commitSHA
        )
    }
}

nonisolated extension GitLabCommitDiffRoute {
    /// Maps the wire route onto the neutral route.
    init(_ route: CommitDiffRoute) {
        self.init(
            projectID: route.projectID,
            commitSHA: route.commitSHA
        )
    }
}

nonisolated extension RepositoryFileRoute {
    /// Maps the neutral route onto the wire route used by the
    /// Live repository loader.
    var wireRoute: GitLabRepositoryFileRoute {
        GitLabRepositoryFileRoute(
            projectID: projectID,
            projectWebURL: projectWebURL,
            ref: ref,
            path: path,
            blobID: blobID
        )
    }
}

nonisolated extension GitLabRepositoryFileRoute {
    /// Maps the wire route onto the neutral route.
    init(_ route: RepositoryFileRoute) {
        self.init(
            projectID: route.projectID,
            projectWebURL: route.projectWebURL,
            ref: route.ref,
            path: route.path,
            blobID: route.blobID
        )
    }
}

nonisolated extension RepositoryFileCommitResponse {
    /// Maps the provider's wire DTO onto the neutral view type.
    init(_ response: GitLabRepositoryFileCommitResponse) {
        self.init(
            filePath: response.filePath,
            branchName: response.branchName
        )
    }
}

/// GitLab adapter exposing the Live project loader behind the
/// provider-neutral capabilities.
nonisolated struct GitLabProjectLoaderAdapter:
    ProjectLoading,
    ProjectResolving,
    Sendable
{
    private let loader: any GitLabProjectLoading
        & GitLabProjectResolving

    init(
        loader: any GitLabProjectLoading
            & GitLabProjectResolving
    ) {
        self.loader = loader
    }

    @concurrent
    func loadProject(
        pathWithNamespace: String
    ) async throws(GitLabSessionClientError)
        -> Project
    {
        Project(
            try await loader.loadProject(
                pathWithNamespace: pathWithNamespace
            )
        )
    }

    @concurrent
    func loadProject(
        pathWithNamespace: String,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<Project>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        try await loader.loadProject(
            pathWithNamespace: pathWithNamespace,
            refreshBehavior: refreshBehavior
        ) {
            await onResponse(
                GitLabAPIResponseEvent(
                    value: Project($0.value),
                    metadata: $0.metadata,
                    source: $0.source,
                    cacheStoredAt: $0.cacheStoredAt
                )
            )
        }
    }

    @concurrent
    func loadProjectsPage(
        for mode: GitLabProjectListMode,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<Project>
    {
        let page = try await loader.loadProjectsPage(
            for: mode,
            after: nextPageURL
        )
        return GitLabResourcePage(
            items: page.projects.map(Project.init),
            nextPageURL: page.nextPageURL
        )
    }

    @concurrent
    func loadProjectsFirstPage(
        for mode: GitLabProjectListMode,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<Project>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        try await loader.loadProjectsFirstPage(
            for: mode,
            refreshBehavior: refreshBehavior
        ) {
            await onPage(
                GitLabResourcePageEvent(
                    page: GitLabResourcePage<Project>(
                        items: $0.page.items
                            .map(Project.init),
                        nextPageURL:
                            $0.page.nextPageURL,
                        totalCount:
                            $0.page.totalCount
                    ),
                    source: $0.source,
                    cacheStoredAt:
                        $0.cacheStoredAt
                )
            )
        }
    }
}

/// GitLab adapter exposing the Live starring service behind the
/// provider-neutral capability.
nonisolated struct GitLabProjectStarringAdapter:
    ProjectStarringServing,
    Sendable
{
    private let service:
        any GitLabProjectStarringServing

    init(
        service: any GitLabProjectStarringServing
    ) {
        self.service = service
    }

    @concurrent
    func isStarred(
        _ project: Project
    ) async throws(GitLabSessionClientError) -> Bool {
        try await service.isStarred(
            GitLabProject(project)
        )
    }

    @concurrent
    func setStarred(
        _ isStarred: Bool,
        for project: Project
    ) async throws(GitLabSessionClientError)
        -> Project
    {
        Project(
            try await service.setStarred(
                isStarred,
                for: GitLabProject(project)
            )
        )
    }
}
