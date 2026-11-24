import Foundation

// GitHub REST v3 public user profile (`GET /user`, `GET /user/{account_id}`).
// https://docs.github.com/en/rest/users/users

private nonisolated extension KeyedDecodingContainer {
    func lossy<Value: Decodable>(
        _ type: Value.Type,
        forKey key: Key
    ) -> Value? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }

    func nonemptyString(forKey key: Key) -> String? {
        guard
            let value = lossy(String.self, forKey: key)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !value.isEmpty
        else {
            return nil
        }
        return value
    }
}

nonisolated struct GitHubUserProfile:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let login: String
    let name: String?
    let type: String?
    let avatarURL: URL?
    let htmlURL: URL?
    let bio: String?
    let company: String?
    let blog: String?
    let location: String?
    let email: String?
    let twitterUsername: String?
    let followers: Int?
    let following: Int?
    let createdAt: Date?

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        login = try container.decode(String.self, forKey: .login)
        name = container.nonemptyString(forKey: .name)
        type = container.nonemptyString(forKey: .type)
        avatarURL = container.lossy(URL.self, forKey: .avatarURL)
        htmlURL = container.lossy(URL.self, forKey: .htmlURL)
        bio = container.nonemptyString(forKey: .bio)
        company = container.nonemptyString(forKey: .company)
        blog = container.nonemptyString(forKey: .blog)
        location = container.nonemptyString(forKey: .location)
        email = container.nonemptyString(forKey: .email)
        twitterUsername = container.nonemptyString(
            forKey: .twitterUsername
        )
        followers = container.lossy(Int.self, forKey: .followers)
        following = container.lossy(Int.self, forKey: .following)
        createdAt = container.lossy(Date.self, forKey: .createdAt)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case login
        case name
        case type
        case avatarURL = "avatar_url"
        case htmlURL = "html_url"
        case bio
        case company
        case blog
        case location
        case email
        case twitterUsername = "twitter_username"
        case followers
        case following
        case createdAt = "created_at"
    }
}
