import Foundation
import Testing

@testable import GitMobile

@Suite("GitHub project starring")
struct GitHubProjectStarringTests {
    private typealias Adapter = GitHubProjectStarringAdapter<GitHubRoutingTransport>

    private static let fullPath = "home-assistant/core"
    private static let starPath = "/user/starred/home-assistant/core"
    private static let repositoryPath = "/repos/home-assistant/core"

    private static func repositoryJSON(starCount: Int) -> Data {
        Data(
            """
            {"id": 12888993, "name": "core", "full_name": "home-assistant/core",
             "owner": {"id": 1, "login": "home-assistant"},
             "private": false, "html_url": "https://github.com/home-assistant/core",
             "stargazers_count": \(starCount), "default_branch": "dev",
             "has_issues": true, "archived": false, "fork": false}
            """.utf8
        )
    }

    private static func makeProject(starCount: Int) throws -> Project {
        Project(
            try JSONDecoder.withGitHubDates().decode(
                GitHubRepository.self,
                from: repositoryJSON(starCount: starCount)
            )
        )
    }

    private static func makeAdapter(
        _ transport: GitHubRoutingTransport
    ) -> Adapter {
        Adapter(
            client: GitHubRESTClient(
                host: GitHubHost.cloud,
                authorization: .personalAccessToken("pat-secret"),
                transport: transport
            )
        )
    }

    @Test("Starring PUTs an empty body, then reads back the new star count")
    func starsAndReadsBack() async throws {
        let transport = GitHubRoutingTransport(routes: [
            Self.starPath: .init(body: Data(), statusCode: 204),
            Self.repositoryPath: .init(
                body: Self.repositoryJSON(starCount: 24_001)
            ),
        ])
        let adapter = Self.makeAdapter(transport)

        let updated = try await adapter.setStarred(
            true,
            for: try Self.makeProject(starCount: 24_000)
        )

        #expect(updated.starCount == 24_001)
        let put = transport.requests.first
        #expect(put?.httpMethod == "PUT")
        #expect(put?.url?.path == Self.starPath)
        #expect(put?.httpBody?.isEmpty == true)
    }

    @Test("Unstarring sends DELETE and reads back the new star count")
    func unstarsAndReadsBack() async throws {
        let transport = GitHubRoutingTransport(routes: [
            Self.starPath: .init(body: Data(), statusCode: 204),
            Self.repositoryPath: .init(
                body: Self.repositoryJSON(starCount: 23_999)
            ),
        ])
        let adapter = Self.makeAdapter(transport)

        let updated = try await adapter.setStarred(
            false,
            for: try Self.makeProject(starCount: 24_000)
        )

        #expect(updated.starCount == 23_999)
        #expect(transport.requests.first?.httpMethod == "DELETE")
        #expect(transport.requests.first?.url?.path == Self.starPath)
    }

    @Test("A 204 means starred and a 404 means not starred")
    func isStarredDistinguishes204And404() async throws {
        let project = try Self.makeProject(starCount: 24_000)

        let starred = GitHubRoutingTransport(routes: [
            Self.starPath: .init(body: Data(), statusCode: 204),
        ])
        let isStarred = try await Self.makeAdapter(starred).isStarred(project)
        #expect(isStarred)

        let notStarred = GitHubRoutingTransport(routes: [:])
        let isNotStarred = try await Self.makeAdapter(notStarred).isStarred(project)
        #expect(!isNotStarred)
    }

    @Test("Non-404 failures while checking the star surface as errors")
    func isStarredSurfacesServerErrors() async throws {
        let transport = GitHubRoutingTransport(routes: [
            Self.starPath: .init(
                body: Data(#"{"message":"Server Error"}"#.utf8),
                statusCode: 500
            ),
        ])
        let project = try Self.makeProject(starCount: 24_000)

        await #expect(
            throws: ProviderError.github(.http(statusCode: 500))
        ) {
            try await Self.makeAdapter(transport).isStarred(project)
        }
    }
}
