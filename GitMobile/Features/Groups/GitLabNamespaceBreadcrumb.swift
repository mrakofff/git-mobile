import Foundation

/// One clickable (or plain) piece of a `group / subgroup / project`
/// breadcrumb.
nonisolated struct GitLabBreadcrumbSegment:
    Equatable,
    Identifiable,
    Sendable
{
    enum Target: Equatable, Sendable {
        case group(GitLabGroupRoute)
        case user(GitLabUserRoute)
        /// The current resource, or a segment the app cannot open.
        case none
    }

    let title: String
    let target: Target

    var id: String {
        switch target {
        case let .group(route): "group:\(route.fullPath)"
        case let .user(route): "user:\(route.id)"
        case .none: "none:\(title)"
        }
    }
}

nonisolated enum GitLabNamespaceBreadcrumb {
    /// Breadcrumb of a project: every namespace segment opens its
    /// group, the project itself (last) is plain.
    static func segments(
        for project: Project
    ) -> [GitLabBreadcrumbSegment] {
        let paths = pathComponents(project.pathWithNamespace)
        guard paths.count > 1 else {
            return [
                GitLabBreadcrumbSegment(
                    title: project.name,
                    target: .none
                )
            ]
        }

        let names = displayNames(
            project.nameWithNamespace,
            matching: paths
        )
        let namespaceCount = paths.count - 1

        // A personal namespace is a single segment that belongs to a
        // user, not a group.
        if
            project.namespace?.kind == "user",
            namespaceCount == 1
        {
            let target: GitLabBreadcrumbSegment.Target =
                project.owner.map {
                    .user(
                        GitLabUserRoute(user: $0)
                    )
                } ?? .none
            return [
                GitLabBreadcrumbSegment(
                    title: names[0],
                    target: target
                ),
                GitLabBreadcrumbSegment(
                    title: project.name,
                    target: .none
                ),
            ]
        }

        return groupSegments(
            paths: Array(paths.dropLast()),
            names: names
        )
            + [
                GitLabBreadcrumbSegment(
                    title: project.name,
                    target: .none
                )
            ]
    }

    /// Breadcrumb of a group: parents open their group, the group
    /// itself (last) is plain.
    static func segments(
        forGroupPath fullPath: String,
        fullName: String?
    ) -> [GitLabBreadcrumbSegment] {
        let paths = pathComponents(fullPath)
        let names = displayNames(
            fullName,
            matching: paths
        )
        let parents = groupSegments(
            paths: Array(paths.dropLast()),
            names: names
        )
        guard let last = names.last else {
            return parents
        }
        return parents
            + [
                GitLabBreadcrumbSegment(
                    title: last,
                    target: .none
                )
            ]
    }

    private static func groupSegments(
        paths: [String],
        names: [String]
    ) -> [GitLabBreadcrumbSegment] {
        paths.indices.map { index in
            GitLabBreadcrumbSegment(
                title: names[index],
                target: .group(
                    GitLabGroupRoute(
                        fullPath: paths[...index]
                            .joined(separator: "/")
                    )
                )
            )
        }
    }

    private static func pathComponents(
        _ path: String
    ) -> [String] {
        path.split(separator: "/").map(String.init)
    }

    /// `full_name` / `name_with_namespace` carry the human names
    /// (`GitLab.org / gitlab-services`). They are used only when they
    /// line up one-to-one with the path; otherwise the path segments
    /// themselves are shown.
    private static func displayNames(
        _ fullName: String?,
        matching paths: [String]
    ) -> [String] {
        guard let fullName else {
            return paths
        }
        let names = fullName
            .components(separatedBy: " / ")
            .map {
                $0.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
            }
        guard
            names.count == paths.count,
            !names.contains(where: \.isEmpty)
        else {
            return paths
        }
        return names
    }
}
