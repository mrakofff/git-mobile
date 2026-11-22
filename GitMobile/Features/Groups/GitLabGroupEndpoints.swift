import Foundation

nonisolated enum GitLabGroupEndpoints {
    static let pageSize = 20

    /// `groupPath` is a numeric id or a full path; the request builder
    /// percent-encodes the slashes of a full path.
    static func group(
        path groupPath: String
    ) -> GitLabAPIRequest<GitLabGroup> {
        .get(
            requires: .read,
            path: ["groups", groupPath]
        )
    }

    static func subgroups(
        path groupPath: String
    ) -> GitLabAPIRequest<[GitLabGroup]> {
        .get(
            requires: .read,
            path: ["groups", groupPath, "subgroups"],
            query: [
                .init(name: "order_by", value: "name"),
                .init(name: "sort", value: "asc"),
                .init(
                    name: "per_page",
                    value: String(pageSize)
                ),
            ]
        )
    }

    static func projects(
        path groupPath: String
    ) -> GitLabAPIRequest<[GitLabProject]> {
        .get(
            requires: .read,
            path: ["groups", groupPath, "projects"],
            query: [
                .init(
                    name: "order_by",
                    value: "last_activity_at"
                ),
                .init(name: "sort", value: "desc"),
                .init(name: "simple", value: "true"),
                .init(
                    name: "per_page",
                    value: String(pageSize)
                ),
            ]
        )
    }
}
