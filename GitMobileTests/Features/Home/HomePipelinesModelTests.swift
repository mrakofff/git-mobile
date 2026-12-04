import Foundation
import Testing
@testable import GitMobile

@Suite("Home pipelines model")
@MainActor
struct HomePipelinesModelTests {
    @Test(
        "A loaded module reloads itself once the last load has gone stale"
    )
    func reloadsStaleContentThroughLoadIfNeeded() async {
        let loader = CountingHomePipelinesLoader()
        let model = HomePipelinesModel(
            loader: loader,
            accountID: nil,
            isAccountCurrent: { true }
        )

        await model.loadIfNeeded()
        #expect(model.status == .loaded)
        #expect(await loader.loadCount == 1)

        await model.loadIfNeeded()
        #expect(await loader.loadCount == 1)

        model.expireForTesting()
        await model.loadIfNeeded()
        #expect(model.status == .loaded)
        #expect(await loader.loadCount == 2)
    }

    @Test("A cancelled load leaves the model able to load again")
    func cancelledLoadDoesNotStickOnLoading() async {
        let loader = HangingThenEmptyLoader()
        let model = HomePipelinesModel(
            loader: loader,
            accountID: nil,
            isAccountCurrent: { true }
        )

        let first = Task { await model.loadIfNeeded() }
        while model.status != .loading {
            await Task.yield()
        }
        first.cancel()
        await first.value

        #expect(model.status == .idle)

        loader.hangs = false
        await model.loadIfNeeded()

        #expect(model.status == .loaded)
    }

    @Test(
        "A detail screen's fresh pipeline lands in the Home row without a reload"
    )
    func pipelineUpdateLandsInHomeRowWithoutReload()
        async throws {
        let accountID = try GitLabAccountID(
            host: try GitLabHost(
                "gitlab.example.com"
            ),
            userID: 3
        )
        let loader = SeededHomePipelinesLoader(
            projectID: 7,
            pipelineID: 30,
            status: "failed"
        )
        let hub = GitLabPipelineUpdateHub()
        let model = HomePipelinesModel(
            loader: loader,
            accountID: accountID,
            pipelineUpdates: hub,
            isAccountCurrent: { true }
        )
        await model.loadIfNeeded()
        #expect(
            model.pipelines.first?.pipeline.status
                .rawValue == "failed"
        )
        model.observePipelineUpdates()

        hub.publish(
            try JSONDecoder().decode(
                GitLabPipeline.self,
                from: Data(
                    """
                    {
                      "id": 30,
                      "project_id": 7,
                      "sha": "abc30",
                      "ref": "main",
                      "status": "running"
                    }
                    """
                    .utf8
                )
            ),
            accountID: accountID,
            source: .network
        )

        #expect(
            model.pipelines.first?.pipeline.status
                .rawValue == "running"
        )
    }

    @Test(
        "Updates from another account do not touch Home rows"
    )
    func foreignAccountUpdateIsIgnored() async throws {
        let loader = SeededHomePipelinesLoader(
            projectID: 7,
            pipelineID: 30,
            status: "failed"
        )
        let hub = GitLabPipelineUpdateHub()
        let model = HomePipelinesModel(
            loader: loader,
            accountID: try GitLabAccountID(
                host: try GitLabHost(
                    "gitlab.example.com"
                ),
                userID: 3
            ),
            pipelineUpdates: hub,
            isAccountCurrent: { true }
        )
        await model.loadIfNeeded()
        model.observePipelineUpdates()

        hub.publish(
            try JSONDecoder().decode(
                GitLabPipeline.self,
                from: Data(
                    """
                    {
                      "id": 30,
                      "project_id": 7,
                      "sha": "abc30",
                      "ref": "main",
                      "status": "running"
                    }
                    """
                    .utf8
                )
            ),
            accountID: try GitLabAccountID(
                host: try GitLabHost(
                    "gitlab.example.com"
                ),
                userID: 9
            ),
            source: .network
        )

        #expect(
            model.pipelines.first?.pipeline.status
                .rawValue == "failed"
        )
    }
}

private final class HangingThenEmptyLoader:
    GitLabHomePipelinesLoading,
    @unchecked Sendable
{
    var hangs = true

    func loadProjects() async throws(GitLabSessionClientError)
        -> [GitLabHomeProject]
    {
        while hangs, !Task.isCancelled {
            await Task.yield()
        }
        if Task.isCancelled {
            throw .api(.cancelled)
        }
        return []
    }

    func loadPipelines(
        _ endpoint: GitLabAPIRequest<[GitLabPipeline]>
    ) async throws(GitLabSessionClientError) -> [GitLabPipeline] {
        []
    }
}

private final class CountingHomePipelinesLoader:
    GitLabHomePipelinesLoading,
    @unchecked Sendable
{
    private let state = LoadCountBox()

    var loadCount: Int {
        get async { await state.value }
    }

    func loadProjects() async throws(GitLabSessionClientError)
        -> [GitLabHomeProject]
    {
        await state.increment()
        return []
    }

    func loadPipelines(
        _ endpoint: GitLabAPIRequest<[GitLabPipeline]>
    ) async throws(GitLabSessionClientError) -> [GitLabPipeline] {
        []
    }
}

private final class SeededHomePipelinesLoader:
    GitLabHomePipelinesLoading,
    @unchecked Sendable
{
    private let projectID: Int
    private let pipelineID: Int
    private let status: String

    init(
        projectID: Int,
        pipelineID: Int,
        status: String
    ) {
        self.projectID = projectID
        self.pipelineID = pipelineID
        self.status = status
    }

    func loadProjects() async throws(GitLabSessionClientError)
        -> [GitLabHomeProject]
    {
        [
            GitLabHomeProject(
                id: projectID,
                name: "platform",
                nameWithNamespace: "acme/platform",
                pathWithNamespace: "acme/platform",
                webURL: nil
            )
        ]
    }

    func loadPipelines(
        _ endpoint: GitLabAPIRequest<[GitLabPipeline]>
    ) async throws(GitLabSessionClientError) -> [GitLabPipeline] {
        [seededPipeline()].compactMap(\.self)
    }

    private func seededPipeline() -> GitLabPipeline? {
        try? JSONDecoder().decode(
            GitLabPipeline.self,
            from: Data(
                """
                {
                  "id": \(pipelineID),
                  "project_id": \(projectID),
                  "sha": "abc\(pipelineID)",
                  "ref": "main",
                  "status": "\(status)"
                }
                """
                .utf8
            )
        )
    }
}

private actor LoadCountBox {
    private(set) var value = 0

    func increment() {
        value += 1
    }
}
