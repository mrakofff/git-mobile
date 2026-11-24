import Foundation
import Synchronization
import Testing

@testable import GitMobile

@Suite("GitHub user profile")
struct GitHubUserProfileTests {
    private static let userJSON = """
    {
      "login": "octocat",
      "id": 583231,
      "avatar_url": "https://avatars.githubusercontent.com/u/583231?v=4",
      "html_url": "https://github.com/octocat",
      "type": "User",
      "name": "The Octocat",
      "company": "@github",
      "blog": "https://github.blog",
      "location": "San Francisco",
      "email": null,
      "bio": "",
      "twitter_username": null,
      "followers": 20000,
      "following": 9,
      "created_at": "2011-01-25T18:44:36Z"
    }
    """

    @Test("Decodes the captured /user body and maps empty fields to nil")
    func decodesProfile() throws {
        let user = try GitHubRESTRequest<GitHubUserProfile>
            .json(path: "user")
            .decode(Data(Self.userJSON.utf8))
        let profile = GitLabUserProfile(gitHub: user)

        #expect(profile.id == 583231)
        #expect(profile.username == "octocat")
        #expect(profile.name == "The Octocat")
        #expect(profile.bio == nil)
        #expect(profile.isBot == false)
        #expect(profile.followers == 20000)
        #expect(profile.following == 9)
        #expect(profile.isFollowed == nil)
        #expect(profile.webURL?.absoluteString == "https://github.com/octocat")
    }

    @Test("Own profile loads GET /user, other users load GET /user/{id}")
    func routesOwnAndOtherProfiles() async throws {
        let transport = GitHubRoutingTransport(
            routes: [
                "/user": .init(body: Data(Self.userJSON.utf8)),
                "/user/42": .init(body: Data(Self.userJSON.utf8)),
            ]
        )
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport
        )
        let service = GitHubUserService(
            client: client,
            currentUserID: 583231
        )
        let loaded = Mutex<[GitLabUserProfile]>([])

        for userID in [583231, 42] {
            try await service.loadProfile(
                userID: userID,
                refreshBehavior: .ifStale
            ) { event in
                loaded.withLock { $0.append(event.value) }
            }
        }

        #expect(
            transport.requests.compactMap { $0.url?.path }
                == ["/user", "/user/42"]
        )
        #expect(loaded.withLock { $0.map(\.username) } == ["octocat", "octocat"])
    }
}
