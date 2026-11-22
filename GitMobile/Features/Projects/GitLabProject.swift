import Foundation

nonisolated struct GitLabProjectRoute:
    Equatable,
    Hashable,
    Sendable
{
    let pathWithNamespace: String
    let initialProject: Project?
    let initialIsStarred: Bool?

    init(
        pathWithNamespace: String,
        initialProject: Project? = nil,
        initialIsStarred: Bool? = nil
    ) {
        self.pathWithNamespace =
            pathWithNamespace
        self.initialProject = initialProject
        self.initialIsStarred =
            initialIsStarred
    }

    init?(
        webURL: URL?,
        for gitLabHost: GitLabHost
    ) {
        guard
            let webURL,
            case let .supported(
                .project(pathWithNamespace)
            ) = GitLabDeepLinkParser.parse(
                webURL,
                for: gitLabHost
            )
        else {
            return nil
        }

        self.init(
            pathWithNamespace:
                pathWithNamespace
        )
    }

    static func == (
        lhs: Self,
        rhs: Self
    ) -> Bool {
        lhs.pathWithNamespace
            == rhs.pathWithNamespace
    }

    func hash(
        into hasher: inout Hasher
    ) {
        hasher.combine(pathWithNamespace)
    }
}

nonisolated enum GitLabProjectListMode:
    String,
    Equatable,
    Hashable,
    Sendable
{
    case recent
    case starred

    var filterName: String {
        switch self {
        case .recent:
            "membership"
        case .starred:
            "starred"
        }
    }

    var title: String {
        switch self {
        case .recent:
            "Recent Projects"
        case .starred:
            "Starred Projects"
        }
    }

    var emptyTitle: String {
        switch self {
        case .recent:
            "No recent projects"
        case .starred:
            "No starred projects"
        }
    }

    var emptyMessage: String {
        switch self {
        case .recent:
            "Projects you belong to will appear here."
        case .starred:
            "Projects you star will appear here."
        }
    }

    var systemImage: String {
        switch self {
        case .recent:
            "clock"
        case .starred:
            "star"
        }
    }
}

nonisolated struct GitLabProject:
    Decodable,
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
    let visibility: ProjectVisibility
    let namespace: ProjectNamespace?
    let issuesAccessLevel:
        ProjectFeatureAccessLevel?
    let mergeRequestsAccessLevel:
        ProjectFeatureAccessLevel?
    var projectDescription: String?
    var openIssuesCount: Int?
    var forksCount: Int?
    /// Only present on projects in a personal namespace.
    var owner: GitLabAPIUser?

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

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case nameWithNamespace = "name_with_namespace"
        case pathWithNamespace = "path_with_namespace"
        case webURL = "web_url"
        case readmeURL = "readme_url"
        case avatarURL = "avatar_url"
        case starCount = "star_count"
        case lastActivityAt = "last_activity_at"
        case defaultBranch = "default_branch"
        case visibility
        case namespace
        case issuesAccessLevel =
            "issues_access_level"
        case mergeRequestsAccessLevel =
            "merge_requests_access_level"
        case projectDescription = "description"
        case openIssuesCount = "open_issues_count"
        case forksCount = "forks_count"
        case owner
    }
}

nonisolated struct GitLabProjectPage:
    Equatable,
    Sendable
{
    let projects: [GitLabProject]
    let nextPageURL: URL?
}

private nonisolated extension String {
    var trimmedNonempty: String? {
        let value = trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return value.isEmpty ? nil : value
    }
}
