import Foundation
import Testing
@testable import GitMobile

@Suite("Home pipelines model")
@MainActor
struct HomePipelinesModelTests {
    @Test("A cancelled load leaves the model able to load again")
    func cancelledLoadDoesNotStickOnLoading() async {
        let loader = HangingThenEmptyLoader()
        let model = HomePipelinesModel(
            loader: loader,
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
