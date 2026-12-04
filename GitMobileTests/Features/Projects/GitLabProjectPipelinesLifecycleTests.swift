import Foundation
import Testing
@testable import GitMobile

/// Screen-lifecycle policy of the project pipelines list: loading on
/// first appearance, polling while something is running, and one
/// revalidation after reappearing when the last load went stale.
@Suite("Project pipelines lifecycle")
@MainActor
struct GitLabProjectPipelinesLifecycleTests {
    @Test(
        "Run visible polls a running pipeline until it reaches a terminal state"
    )
    func pollsUntilTerminal() async throws {
        let loader = LifecycleOverviewLoader(
            pipelinesPages: [
                [try pipeline(id: 3, status: "running")],
                [try pipeline(id: 3, status: "success")],
            ]
        )
        let pollGate = PipelinePollGate()
        let model = makeModel(
            loader: loader,
            pollWaiter: { try await pollGate.wait() }
        )

        let task = Task {
            await model.runVisible(isSceneActive: true)
        }
        try await pollGate.waitUntilCallCount(1)
        await pollGate.advance()
        await task.value

        #expect(await pollGate.callCount == 1)
        #expect(
            model.pipelines.items.first?.status.rawValue
                == "success"
        )
        #expect(await loader.projectPipelinesCalls == 2)
    }

    @Test(
        "A reappearing screen revalidates a stale finished list"
    )
    func revalidatesStaleListOnReappear() async throws {
        let loader = LifecycleOverviewLoader(
            pipelinesPages: [
                [try pipeline(id: 3, status: "failed")],
            ]
        )
        let model = makeModel(loader: loader)

        await model.runVisible(isSceneActive: true)
        #expect(await loader.projectPipelinesCalls == 1)

        // The last load is marked stale: the next visible run must
        // refresh even though nothing is actively changing.
        model.expireForTesting()
        await model.runVisible(isSceneActive: true)

        #expect(await loader.projectPipelinesCalls == 2)
    }

    @Test(
        "A reappearing screen keeps a fresh list without a request"
    )
    func keepsFreshListOnReappear() async throws {
        let loader = LifecycleOverviewLoader(
            pipelinesPages: [
                [try pipeline(id: 3, status: "success")],
            ]
        )
        let model = makeModel(loader: loader)

        await model.runVisible(isSceneActive: true)
        #expect(await loader.projectPipelinesCalls == 1)

        await model.runVisible(isSceneActive: true)

        #expect(await loader.projectPipelinesCalls == 1)
    }

    @Test(
        "An inactive scene neither loads nor polls"
    )
    func inactiveSceneDoesNothing() async throws {
        let loader = LifecycleOverviewLoader(
            pipelinesPages: [
                [try pipeline(id: 3, status: "running")],
            ]
        )
        let pollGate = PipelinePollGate()
        let model = makeModel(
            loader: loader,
            pollWaiter: { try await pollGate.wait() }
        )

        await model.runVisible(isSceneActive: false)

        #expect(await loader.projectPipelinesCalls == 0)
        #expect(!model.pipelines.hasLoaded)
        #expect(await pollGate.callCount == 0)
    }

    @Test(
        "A detail screen's fresh pipeline lands in the row without a reload"
    )
    func pipelineUpdateLandsInRowWithoutReload()
        async throws
    {
        let loader = LifecycleOverviewLoader(
            pipelinesPages: [
                [try pipeline(id: 3, status: "failed")],
            ]
        )
        let hub = GitLabPipelineUpdateHub()
        let model = makeModel(
            loader: loader,
            pipelineUpdates: hub
        )

        await model.runVisible(isSceneActive: true)
        #expect(
            await loader.projectPipelinesCalls == 1
        )
        #expect(
            model.pipelines.items.first?.status
                .rawValue == "failed"
        )

        // The detail screen revalidated (ran retry) and
        // published the new running state; the row takes
        // it by id without re-loading the list.
        hub.publish(
            try pipeline(id: 3, status: "running"),
            accountID: Self.testAccountID,
            source: .network
        )

        #expect(
            model.pipelines.items.first?.status
                .rawValue == "running"
        )
        #expect(
            await loader.projectPipelinesCalls == 1
        )
    }

    @Test(
        "A restart published by the detail screen turns the settled row active again"
    )
    func settledRowFollowsRestartUpdate() async throws {
        let loader = LifecycleOverviewLoader(
            pipelinesPages: [
                [try pipeline(id: 3, status: "success")],
            ]
        )
        let hub = GitLabPipelineUpdateHub()
        let model = makeModel(
            loader: loader,
            pipelineUpdates: hub
        )

        await model.runVisible(isSceneActive: true)
        let callsAfterLoad = await loader
            .projectPipelinesCalls
        #expect(callsAfterLoad == 1)

        hub.publish(
            try pipeline(id: 3, status: "running"),
            accountID: Self.testAccountID,
            source: .network
        )
        #expect(
            model.pipelines.items.first?.status
                .rawValue == "running"
        )
    }

    @Test(
        "The screen revalidation TTL counts as stale only past the boundary"
    )
    func screenPolicyTTL() throws {        let now = Date()
        #expect(
            PipelineScreenPolicy.isStale(
                since: now, now: now
            ) == false
        )
        #expect(
            PipelineScreenPolicy.isStale(
                since: now.addingTimeInterval(
                    -PipelineScreenPolicy
                        .revalidationTTL
                ),
                now: now
            ) == false
        )
        #expect(
            PipelineScreenPolicy.isStale(
                since: now.addingTimeInterval(
                    -PipelineScreenPolicy
                        .revalidationTTL
                        - 1
                ),
                now: now
            ) == true
        )
        #expect(
            PipelineScreenPolicy.isStale(
                since: nil, now: now
            ) == true
        )
    }

    private static let testAccountID = try! GitLabAccountID(
        host: try! GitLabHost("gitlab.example.com"),
        userID: 17
    )

    private func makeModel(
        loader: LifecycleOverviewLoader,
        pollWaiter: @escaping GitLabPipelinePollWaiter = {
            try await Task.sleep(
                for: .seconds(60 * 60)
            )
        },
        pipelineUpdates: GitLabPipelineUpdateHub =
            GitLabPipelineUpdateHub()
    ) -> GitLabProjectPipelinesModel {
        GitLabProjectPipelinesModel(
            accountID: GitLabAccountID(
                host: try! GitLabHost(
                    "gitlab.example.com"
                ),
                userID: 17
            ),
            projectID: 42,
            loader: loader,
            pollWaiter: pollWaiter,
            pipelineUpdates: pipelineUpdates,
            isAccountCurrent: { true }
        )
    }

    private func pipeline(
        id: Int,
        status: String
    ) throws -> GitLabPipeline {
        try JSONDecoder().decode(
            GitLabPipeline.self,
            from: Data(
                """
                {
                  "id": \(id),
                  "project_id": 42,
                  "sha": "abc\(id)",
                  "ref": "main",
                  "status": "\(status)"
                }
                """
                .utf8
            )
        )
    }
}

/// Project overview loader that only serves the pipelines pages the
/// lifecycle model reads; every other overview surface is unused here.
private actor LifecycleOverviewLoader {
    private let pages: [[GitLabPipeline]]
    private(set) var projectPipelinesCalls = 0

    init(
        pipelinesPages: [[GitLabPipeline]]
    ) {
        self.pages = pipelinesPages
    }

    func loadPipelinesPage(
        projectID: Int,
        after nextPageURL: URL?
    ) throws(ProviderError) -> ResourcePage<GitLabPipeline> {
        #expect(nextPageURL == nil)
        #expect(projectID == 42)
        defer { projectPipelinesCalls += 1 }
        guard
            projectPipelinesCalls < pages.count
        else {
            return ResourcePage(
                items: pages[pages.count - 1],
                nextPageURL: nil
            )
        }
        return ResourcePage(
            items: pages[projectPipelinesCalls],
            nextPageURL: nil
        )
    }
}

extension LifecycleOverviewLoader:
    ProjectOverviewLoading
{
    func loadLanguages(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabProjectLanguage]
    {
        fatalError("Not used by lifecycle tests")
    }

    func loadOpenMergeRequestCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        fatalError("Not used by lifecycle tests")
    }

    func loadBranchCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        fatalError("Not used by lifecycle tests")
    }

    func loadTagCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        fatalError("Not used by lifecycle tests")
    }

    func loadLatestPipeline(
        projectID: Int
    ) async throws(ProviderError) -> GitLabPipeline? {
        fatalError("Not used by lifecycle tests")
    }
}
