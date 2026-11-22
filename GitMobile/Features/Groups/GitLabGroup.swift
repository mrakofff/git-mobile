import Foundation

/// Navigation value for the group screen. Groups are addressed by
/// their full path (`parent/child`), which the Groups API accepts
/// wherever it takes an id, so a breadcrumb can open a parent without
/// loading anything first.
nonisolated struct GitLabGroupRoute:
    Equatable,
    Hashable,
    Sendable
{
    let fullPath: String
}

/// `GET /groups/:id` and the items of `/groups/:id/subgroups`.
nonisolated struct GitLabGroup:
    Decodable,
    Equatable,
    Identifiable,
    Sendable
{
    let id: Int
    let name: String
    let path: String
    let fullName: String?
    let fullPath: String
    let description: String?
    let visibility: ProjectVisibility?
    let avatarURL: URL?
    let webURL: URL?
    let parentID: Int?

    var route: GitLabGroupRoute {
        GitLabGroupRoute(fullPath: fullPath)
    }

    var safeAvatarURL: URL? {
        GitLabWebURL.validated(avatarURL)
    }

    var safeWebURL: URL? {
        GitLabWebURL.validated(webURL)
    }

    var trimmedDescription: String? {
        let value = description?.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return value?.isEmpty == false ? value : nil
    }

    var avatarMark: String {
        String(
            name.first(where: \.isLetter)
                ?? name.first
                ?? "G"
        )
        .uppercased()
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case path
        case fullName = "full_name"
        case fullPath = "full_path"
        case description
        case visibility
        case avatarURL = "avatar_url"
        case webURL = "web_url"
        case parentID = "parent_id"
    }
}
