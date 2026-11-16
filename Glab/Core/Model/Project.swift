import Foundation

/// Provider-neutral view-facing project value. Mapped from the
/// provider's wire DTO in the provider adapter; views and models in
/// the projects vertical only ever see this type.
nonisolated struct Project:
    Equatable,
    Identifiable,
    Sendable
{
    let id: Int
    let name: String
    let nameWithNamespace: String
    let pathWithNamespace: String
    let webURL: URL?
    let readmeURL: URL?
    let avatarURL: URL?
    let starCount: Int
    let lastActivityAt: Date
    let defaultBranch: String?
    let visibility: GitLabProjectVisibility
    let namespace: GitLabProjectNamespace?
    let issuesAccessLevel: GitLabProjectFeatureAccessLevel?
    let mergeRequestsAccessLevel:
        GitLabProjectFeatureAccessLevel?
    var projectDescription: String?
    var openIssuesCount: Int?
    var forksCount: Int?

    var safeWebURL: URL? {
        GitLabWebURL.validated(webURL)
    }

    var safeAvatarURL: URL? {
        GitLabWebURL.validated(avatarURL)
    }

    var safeReadmeURL: URL? {
        GitLabWebURL.validated(readmeURL)
    }

    var namespaceTitle: String {
        if let fullPath = namespace?.fullPath.trimmedNonempty {
            return fullPath
        }

        let components = pathWithNamespace.split(separator: "/")
        guard components.count > 1 else {
            return "Project"
        }
        return components.dropLast().joined(separator: "/")
    }

    var trimmedDescription: String? {
        projectDescription?.trimmedNonempty
    }

    var avatarMark: String {
        let components = name.components(
            separatedBy: CharacterSet.alphanumerics.inverted
        )
        .filter { !$0.isEmpty }

        guard let first = components.first else {
            return "GL"
        }
        guard let last = components.dropFirst().last else {
            return String(first.prefix(2)).uppercased()
        }

        return (
            String(first.prefix(1))
                + String(last.prefix(1))
        )
        .uppercased()
    }
}

nonisolated protocol ProjectResolving:
    Sendable
{
    func loadProject(
        pathWithNamespace: String
    ) async throws(GitLabSessionClientError)
        -> Project

    func loadProject(
        pathWithNamespace: String,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<Project>
            ) async -> Void
    ) async throws(GitLabSessionClientError)
}

extension ProjectResolving {
    func loadProject(
        pathWithNamespace: String,
        refreshBehavior:
            GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<Project>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        let project = try await loadProject(
            pathWithNamespace:
                pathWithNamespace
        )
        await onResponse(
            GitLabAPIResponseEvent(
                value: project,
                metadata:
                    GitLabResponseMetadata(),
                source: .network
            )
        )
    }
}

nonisolated protocol ProjectLoading:
    Sendable
{
    func loadProjectsPage(
        for mode: GitLabProjectListMode,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<Project>

    func loadProjectsFirstPage(
        for mode: GitLabProjectListMode,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<Project>
            ) async -> Void
    ) async throws(GitLabSessionClientError)
}

extension ProjectLoading {
    func loadProjectsFirstPage(
        for mode: GitLabProjectListMode,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                GitLabResourcePageEvent<Project>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        let page = try await loadProjectsPage(
            for: mode,
            after: nil
        )
        await onPage(
            GitLabResourcePageEvent(
                page: page,
                source: .network
            )
        )
    }
}

nonisolated protocol ProjectStarringServing:
    Sendable
{
    func isStarred(
        _ project: Project
    ) async throws(GitLabSessionClientError) -> Bool

    func setStarred(
        _ isStarred: Bool,
        for project: Project
    ) async throws(GitLabSessionClientError)
        -> Project
}

private nonisolated extension String {
    var trimmedNonempty: String? {
        let value = trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return value.isEmpty ? nil : value
    }
}
