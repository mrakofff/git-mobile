import Foundation
import Testing

@testable import GitMobile

/// Synthetic fixtures: every uuid, name and URL is made up.
@Suite("Bitbucket project adapters")
struct BitbucketProjectAdaptersTests {
    private static let base = "https://api.bitbucket.org/2.0"
    private static let workspacesURL =
        "\(base)/user/workspaces?pagelen=100"

    private static func reposURL(_ workspace: String) -> String {
        "\(base)/repositories/\(workspace)?sort=-updated_on&pagelen=100"
    }

    // MARK: - Mapping

    @Test("Maps a repository onto Project without stars or issues")
    func mapsRepository() throws {
        let repository = try Self.decodeRepository(
            Self.repositoryJSON(
                uuid: "{aaaaaaaa-0000-4000-8000-000000000001}",
                workspace: "team-a",
                slug: "alpha",
                updatedOn: "2026-11-25T13:39:29.500000+00:00",
                mainBranch: "trunk"
            )
        )

        let project = Project(repository)

        #expect(
            project.id == BitbucketStableID.int(
                forUUID: "{aaaaaaaa-0000-4000-8000-000000000001}"
            )
        )
        #expect(project.id >= 0)
        #expect(project.name == "Alpha")
        #expect(project.pathWithNamespace == "team-a/alpha")
        #expect(project.nameWithNamespace == "team-a/alpha")
        #expect(project.projectDescription == "About alpha")
        #expect(project.visibility == .privateAccess)
        #expect(project.defaultBranch == "trunk")
        #expect(
            project.webURL?.absoluteString
                == "https://bitbucket.org/team-a/alpha"
        )
        #expect(
            project.avatarURL?.absoluteString
                == "https://example.invalid/avatar/alpha.png"
        )
        #expect(project.namespace?.fullPath == "team-a")
        #expect(project.starCount == 0)
        #expect(project.openIssuesCount == nil)
        #expect(project.forksCount == nil)
    }

    @Test("A missing mainbranch gives a nil default branch")
    func emptyRepositoryHasNoDefaultBranch() throws {
        let repository = try Self.decodeRepository(
            Self.repositoryJSON(
                uuid: "{aaaaaaaa-0000-4000-8000-000000000002}",
                workspace: "team-a",
                slug: "empty",
                updatedOn: "2026-11-25T13:39:29+00:00",
                mainBranch: nil,
                isPrivate: false
            )
        )

        let project = Project(repository)

        #expect(project.defaultBranch == nil)
        #expect(project.visibility == .publicAccess)
    }

    // MARK: - List

    @Test("Lists every workspace, follows next, sorts newest first")
    func listsAllWorkspaces() async throws {
        let nextURL =
            "\(Self.base)/repositories/team-a?sort=-updated_on&pagelen=100&page=2"
        let transport = BitbucketRoutingTransport([
            Self.workspacesURL: .json(
                Self.page(
                    [Self.workspaceAccessJSON("team-a")]
                        + [Self.workspaceAccessJSON("team-b")]
                )
            ),
            Self.reposURL("team-a"): .json(
                Self.page(
                    [
                        Self.repositoryJSON(
                            uuid: "{a-1}",
                            workspace: "team-a",
                            slug: "oldest",
                            updatedOn: "2026-01-01T00:00:00+00:00"
                        )
                    ],
                    next: nextURL
                )
            ),
            nextURL: .json(
                Self.page([
                    Self.repositoryJSON(
                        uuid: "{a-2}",
                        workspace: "team-a",
                        slug: "newest",
                        updatedOn: "2026-03-01T00:00:00+00:00"
                    )
                ])
            ),
            Self.reposURL("team-b"): .json(
                Self.page([
                    Self.repositoryJSON(
                        uuid: "{b-1}",
                        workspace: "team-b",
                        slug: "middle",
                        updatedOn: "2026-02-01T00:00:00+00:00"
                    )
                ])
            ),
        ])
        let (loader, resolver) = Self.makeLoader(transport)

        let page = try await loader.loadProjectsPage(
            for: .recent,
            after: nil
        )

        #expect(
            page.items.map(\.pathWithNamespace) == [
                "team-a/newest", "team-b/middle", "team-a/oldest",
            ]
        )
        #expect(page.nextPageURL == nil)
        #expect(transport.requestCount == 4)
        // The resolver is filled from the list.
        #expect(
            resolver.path(projectID: page.items[0].id)
                == "team-a/newest"
        )
        #expect(
            transport.requestedURLs.allSatisfy {
                $0.hasPrefix("https://api.bitbucket.org/2.0/")
            }
        )
    }

    @Test("The workspace list is requested once per session")
    func cachesWorkspaces() async throws {
        let transport = BitbucketRoutingTransport([
            Self.workspacesURL: .json(
                Self.page([Self.workspaceAccessJSON("team-a")])
            ),
            Self.reposURL("team-a"): .json(Self.page([])),
        ])
        let (loader, _) = Self.makeLoader(transport)

        _ = try await loader.loadProjectsPage(for: .recent, after: nil)
        _ = try await loader.loadProjectsPage(for: .recent, after: nil)

        let workspaceRequests = transport.requestedURLs.filter {
            $0.contains("/user/workspaces")
        }
        #expect(workspaceRequests.count == 1)
        #expect(transport.requestCount == 3)
    }

    @Test("An empty workspace and one without access keep the list")
    func emptyAndForbiddenWorkspacesDoNotFailTheList() async throws {
        let transport = BitbucketRoutingTransport([
            Self.workspacesURL: .json(
                Self.page(
                    [
                        Self.workspaceAccessJSON("empty-ws"),
                        Self.workspaceAccessJSON("locked-ws"),
                        Self.workspaceAccessJSON("team-a"),
                    ]
                )
            ),
            Self.reposURL("empty-ws"): .json(Self.page([])),
            Self.reposURL("locked-ws"): .status(403),
            Self.reposURL("team-a"): .json(
                Self.page([
                    Self.repositoryJSON(
                        uuid: "{a-1}",
                        workspace: "team-a",
                        slug: "alpha",
                        updatedOn: "2026-01-01T00:00:00+00:00"
                    )
                ])
            ),
        ])
        let (loader, _) = Self.makeLoader(transport)

        let page = try await loader.loadProjectsPage(
            for: .recent,
            after: nil
        )

        #expect(page.items.map(\.pathWithNamespace) == ["team-a/alpha"])
    }

    @Test("A network error on one workspace gives a partial result")
    func networkErrorOnOneWorkspaceIsPartial() async throws {
        let transport = BitbucketRoutingTransport([
            Self.workspacesURL: .json(
                Self.page(
                    [
                        Self.workspaceAccessJSON("flaky-ws"),
                        Self.workspaceAccessJSON("team-a"),
                    ]
                )
            ),
            Self.reposURL("flaky-ws"): .urlError(.notConnectedToInternet),
            Self.reposURL("team-a"): .json(
                Self.page([
                    Self.repositoryJSON(
                        uuid: "{a-1}",
                        workspace: "team-a",
                        slug: "alpha",
                        updatedOn: "2026-01-01T00:00:00+00:00"
                    )
                ])
            ),
        ])
        let (loader, _) = Self.makeLoader(transport)

        let page = try await loader.loadProjectsPage(
            for: .recent,
            after: nil
        )

        #expect(page.items.map(\.pathWithNamespace) == ["team-a/alpha"])
    }

    @Test("When every workspace fails the error is surfaced")
    func allWorkspacesFailing() async throws {
        let transport = BitbucketRoutingTransport([
            Self.workspacesURL: .json(
                Self.page([Self.workspaceAccessJSON("flaky-ws")])
            ),
            Self.reposURL("flaky-ws"): .urlError(.timedOut),
        ])
        let (loader, _) = Self.makeLoader(transport)

        await #expect(
            throws: ProviderError.api(.connectivity(.timedOut))
        ) {
            try await loader.loadProjectsPage(for: .recent, after: nil)
        }
    }

    @Test("An invalid token aborts instead of listing nothing")
    func unauthenticatedAborts() async throws {
        let transport = BitbucketRoutingTransport([
            Self.workspacesURL: .json(
                Self.page(
                    [
                        Self.workspaceAccessJSON("team-a"),
                        Self.workspaceAccessJSON("team-b"),
                    ]
                )
            ),
            Self.reposURL("team-a"): .status(401),
        ])
        let (loader, _) = Self.makeLoader(transport)

        await #expect(throws: ProviderError.api(.unauthenticated)) {
            try await loader.loadProjectsPage(for: .recent, after: nil)
        }
        #expect(transport.requestCount == 2)
    }

    @Test("The starred list is empty and sends no request")
    func starredIsEmpty() async throws {
        let transport = BitbucketRoutingTransport([:])
        let (loader, _) = Self.makeLoader(transport)

        let page = try await loader.loadProjectsPage(
            for: .starred,
            after: nil
        )

        #expect(page.items.isEmpty)
        #expect(transport.requestCount == 0)
    }

    // MARK: - Detail & resolver

    @Test("Loads one repository by workspace/slug and remembers it")
    func loadsProject() async throws {
        let transport = BitbucketRoutingTransport([
            "\(Self.base)/repositories/team-a/alpha": .json(
                Self.repositoryJSON(
                    uuid: "{a-1}",
                    workspace: "team-a",
                    slug: "alpha",
                    updatedOn: "2026-01-01T00:00:00+00:00"
                )
            )
        ])
        let (loader, resolver) = Self.makeLoader(transport)

        let project = try await loader.loadProject(
            pathWithNamespace: "team-a/alpha"
        )

        #expect(project.pathWithNamespace == "team-a/alpha")
        #expect(resolver.path(projectID: project.id) == "team-a/alpha")
    }

    @Test("A path without a slug is not found, with no request")
    func invalidPathIsNotFound() async throws {
        let transport = BitbucketRoutingTransport([:])
        let (loader, _) = Self.makeLoader(transport)

        await #expect(throws: ProviderError.api(.notFound)) {
            try await loader.loadProject(pathWithNamespace: "team-a")
        }
        #expect(transport.requestCount == 0)
    }

    @Test("A cold start restores the path from the web URL")
    func resolverRestoresFromWebURL() throws {
        let resolver = BitbucketRepositoryPathResolver()
        let webURL = try #require(
            URL(string: "https://bitbucket.org/team-a/alpha")
        )

        // Nothing is known yet: only the saved project's URL.
        #expect(resolver.path(projectID: 42) == nil)
        #expect(
            resolver.resolve(projectID: 42, webURL: webURL)
                == "team-a/alpha"
        )
        // Remembered: no URL needed on the next call.
        #expect(resolver.path(projectID: 42) == "team-a/alpha")
        #expect(
            resolver.resolve(projectID: 42, webURL: nil)
                == "team-a/alpha"
        )
    }

    @Test("The web URL path ignores deeper components and other hosts")
    func webURLParsing() throws {
        let deep = try #require(
            URL(string: "https://bitbucket.org/team-a/alpha/src/main/")
        )
        let foreign = try #require(
            URL(string: "https://example.invalid/team-a/alpha")
        )
        let short = try #require(
            URL(string: "https://bitbucket.org/team-a")
        )

        #expect(BitbucketRepositoryPath.path(from: deep) == "team-a/alpha")
        #expect(BitbucketRepositoryPath.path(from: foreign) == nil)
        #expect(BitbucketRepositoryPath.path(from: short) == nil)
    }

    // MARK: - Helpers

    private static func makeLoader(
        _ transport: BitbucketRoutingTransport
    ) -> (
        BitbucketProjectLoaderAdapter<BitbucketRoutingTransport>,
        BitbucketRepositoryPathResolver
    ) {
        let resolver = BitbucketRepositoryPathResolver()
        let loader = BitbucketProjectLoaderAdapter(
            client: BitbucketRESTClient(
                authorization: BitbucketAuthorization(token: "bb-secret"),
                transport: transport
            ),
            resolver: resolver,
            workspaceCache: BitbucketWorkspaceCache()
        )
        return (loader, resolver)
    }

    private static func decodeRepository(
        _ json: String
    ) throws -> BitbucketRepository {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .customBitbucketISO8601
        return try decoder.decode(
            BitbucketRepository.self,
            from: Data(json.utf8)
        )
    }

    private static func workspaceAccessJSON(_ slug: String) -> String {
        """
        {"type":"workspace_access","administrator":false,
         "workspace":{"type":"workspace","uuid":"{ws-\(slug)}",
         "slug":"\(slug)","name":"\(slug.uppercased())"}}
        """
    }

    private static func repositoryJSON(
        uuid: String,
        workspace: String,
        slug: String,
        updatedOn: String,
        mainBranch: String? = "main",
        isPrivate: Bool = true
    ) -> String {
        let mainBranchJSON =
            mainBranch.map {
                #""mainbranch":{"type":"branch","name":"\#($0)"},"#
            } ?? ""
        return """
        {"type":"repository","uuid":"\(uuid)","slug":"\(slug)",
         "full_name":"\(workspace)/\(slug)",
         "name":"\(slug.prefix(1).uppercased() + slug.dropFirst())",
         "description":"About \(slug)","is_private":\(isPrivate),
         "created_on":"2025-01-01T00:00:00+00:00",
         "updated_on":"\(updatedOn)",
         \(mainBranchJSON)
         "workspace":{"type":"workspace","uuid":"{ws-\(workspace)}",
          "slug":"\(workspace)","name":"\(workspace.uppercased())"},
         "links":{
          "html":{"href":"https://bitbucket.org/\(workspace)/\(slug)"},
          "avatar":{"href":"https://example.invalid/avatar/\(slug).png"}}}
        """
    }

    private static func page(
        _ values: [String],
        next: String? = nil
    ) -> String {
        let nextJSON = next.map { #","next":"\#($0)""# } ?? ""
        return """
        {"pagelen":100,"page":1,"values":[\(values.joined(separator: ","))]\(nextJSON)}
        """
    }
}

/// Answers each exact request URL with a canned outcome and records
/// what was asked; an unknown URL is a 404.
nonisolated final class BitbucketRoutingTransport:
    GitLabHTTPTransport,
    @unchecked Sendable
{
    enum Outcome: Sendable {
        case json(String)
        case status(Int)
        case urlError(URLError.Code)
    }

    private let routes: [String: Outcome]
    private let lock = NSLock()
    private var recorded: [String] = []

    init(_ routes: [String: Outcome]) {
        self.routes = routes
    }

    var requestedURLs: [String] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    var requestCount: Int {
        requestedURLs.count
    }

    func data(
        for request: URLRequest
    ) async throws -> (Data, URLResponse) {
        let url = request.url?.absoluteString ?? ""
        record(url)

        let outcome = routes[url] ?? .status(404)
        switch outcome {
        case let .json(body):
            return (Data(body.utf8), Self.response(url: url, status: 200))
        case let .status(status):
            return (Data(), Self.response(url: url, status: status))
        case let .urlError(code):
            throw URLError(code)
        }
    }

    private func record(_ url: String) {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(url)
    }

    private static func response(url: String, status: Int) -> HTTPURLResponse {
        HTTPURLResponse(
            url: URL(string: url)!,
            statusCode: status,
            httpVersion: "HTTP/2",
            headerFields: nil
        )!
    }
}
