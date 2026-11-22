import Foundation
import Testing
@testable import GitMobile

@Suite("GitLab group model")
@MainActor
struct GitLabGroupModelTests {
    private let route = GitLabGroupRoute(fullPath: "acme")

    @Test("Loads the group with its subgroups and projects")
    func loadsEverything() async throws {
        let loader = FakeGroupLoader()
        let model = GitLabGroupModel(route: route, loader: loader)

        await model.loadIfNeeded()

        #expect(model.group?.name == "Acme")
        #expect(model.subgroups.items.map(\.fullPath) == ["acme/mobile"])
        #expect(model.projects.items.map(\.id) == [1])
        #expect(model.authenticationFailure == nil)
    }

    @Test("Follows the next page of projects")
    func pagesProjects() async throws {
        let nextURL = try #require(
            URL(string: "https://gitlab.example.com/api/v4/p?page=2")
        )
        var loader = FakeGroupLoader()
        loader.firstProjects = ResourcePage(
            items: [makeTestProject(id: 1)],
            nextPageURL: nextURL
        )
        loader.nextProjects = ResourcePage(
            items: [makeTestProject(id: 2)],
            nextPageURL: nil
        )
        let model = GitLabGroupModel(route: route, loader: loader)

        await model.loadIfNeeded()
        await model.projects.loadNextPageIfNeeded(
            after: makeTestProject(id: 1)
        )

        #expect(model.projects.items.map(\.id) == [1, 2])
        #expect(model.projects.nextPageURL == nil)
    }

    @Test("A failed group load leaves the screen in a retryable failure")
    func failedGroup() async {
        var loader = FakeGroupLoader()
        loader.groupError = .api(.notFound)
        let model = GitLabGroupModel(route: route, loader: loader)

        await model.loadIfNeeded()

        #expect(model.group == nil)
        #expect(model.detail.state == .failed(.api(.notFound)))
    }

    @Test("Expired authentication in any list surfaces for re-sign-in")
    func authenticationFailure() async {
        var loader = FakeGroupLoader()
        loader.projectsError = .api(.unauthenticated)
        let model = GitLabGroupModel(route: route, loader: loader)

        await model.loadIfNeeded()

        #expect(model.authenticationFailure == .api(.unauthenticated))
    }
}

private nonisolated struct FakeGroupLoader: GitLabGroupLoading {
    var groupError: ProviderError?
    var projectsError: ProviderError?
    var firstProjects = ResourcePage(
        items: [makeTestProject(id: 1)],
        nextPageURL: nil
    )
    var nextProjects = ResourcePage<Project>(
        items: [],
        nextPageURL: nil
    )

    static let group = GitLabGroup(
        id: 1,
        name: "Acme",
        path: "acme",
        fullName: "Acme",
        fullPath: "acme",
        description: nil,
        visibility: .publicAccess,
        avatarURL: nil,
        webURL: nil,
        parentID: nil
    )

    static let subgroup = GitLabGroup(
        id: 2,
        name: "Mobile",
        path: "mobile",
        fullName: "Acme / Mobile",
        fullPath: "acme/mobile",
        description: nil,
        visibility: .privateAccess,
        avatarURL: nil,
        webURL: nil,
        parentID: 1
    )

    func loadGroup(
        path: String
    ) async throws(ProviderError) -> GitLabGroup {
        if let groupError { throw groupError }
        return Self.group
    }

    func loadGroup(
        path: String,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabGroup>
            ) async -> Void
    ) async throws(ProviderError) {
        if let groupError { throw groupError }
        await onResponse(
            APIResponseEvent(
                value: Self.group,
                metadata: ResponseMetadata(),
                source: .network
            )
        )
    }

    func loadSubgroupsPage(
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<GitLabGroup> {
        ResourcePage(items: [Self.subgroup], nextPageURL: nil)
    }

    func loadSubgroupsFirstPage(
        path: String,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<GitLabGroup>
            ) async -> Void
    ) async throws(ProviderError) {
        await onPage(
            ResourcePageEvent(
                page: try await loadSubgroupsPage(
                    path: path,
                    after: nil
                ),
                source: .network
            )
        )
    }

    func loadProjectsPage(
        path: String,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<Project> {
        if let projectsError { throw projectsError }
        return nextPageURL == nil ? firstProjects : nextProjects
    }

    func loadProjectsFirstPage(
        path: String,
        refreshBehavior: CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<Project>
            ) async -> Void
    ) async throws(ProviderError) {
        await onPage(
            ResourcePageEvent(
                page: try await loadProjectsPage(
                    path: path,
                    after: nil
                ),
                source: .network
            )
        )
    }
}
