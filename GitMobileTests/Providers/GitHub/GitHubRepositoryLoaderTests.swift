import Foundation
import Testing

@testable import GitMobile

@Suite("GitHub repository loader")
struct GitHubRepositoryLoaderTests {
    private func reply(_ object: Any) throws -> GitHubRoutingTransport.Reply {
        .init(body: try JSONSerialization.data(withJSONObject: object))
    }

    private func loader(
        _ transport: GitHubRoutingTransport
    ) -> GitHubRepositoryLoaderAdapter<GitHubRoutingTransport> {
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport
        )
        let resolver = GitHubRepositoryPathResolver(client: client)
        resolver.remember(repositoryID: 7, fullPath: "octo/hello")
        return GitHubRepositoryLoaderAdapter(
            client: client,
            resolver: resolver
        )
    }

    @Test("Root tree listing requests the contents endpoint, not the repository")
    func rootTreeUsesContentsEndpoint() async throws {
        // `GET /repos/{o}/{r}` answers with an object; if the loader
        // forgets `/contents` it decodes that as a listing and fails.
        let transport = GitHubRoutingTransport(routes: [
            "/repos/octo/hello?ref=master": try reply(["id": 7]),
            "/repos/octo/hello/contents?ref=master": try reply([
                [
                    "name": "README.md",
                    "path": "README.md",
                    "sha": "blob1",
                    "size": 100,
                    "type": "file",
                ]
            ]),
        ])

        let page = try await loader(transport).loadTreePage(
            projectID: 7,
            ref: "master",
            path: "",
            after: nil
        )

        #expect(page.items.map(\.name) == ["README.md"])
    }
}
