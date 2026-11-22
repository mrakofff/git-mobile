import Foundation
import Testing
@testable import GitMobile

@Suite("GitLab deep-link route resolver")
struct GitLabDeepLinkRouteResolverTests {
    @Test("Projects route without an API lookup")
    func resolvesProjectDirectly() async throws {
        let projects = RecordingProjectResolver()
        let resolver =
            GitLabDeepLinkRouteResolver(
                projectLoader: projects,
                pipelineLoader:
                    RecordingPipelineLoader()
            )

        let route = try await resolver.resolve(
            .project(
                pathWithNamespace:
                    "group/project"
            )
        )

        #expect(
            route == .project(
                GitLabProjectRoute(
                    pathWithNamespace:
                        "group/project"
                )
            )
        )
        #expect(await projects.paths.isEmpty)
    }

    @Test("Resolves issue and merge-request project paths to numeric routes")
    func resolvesWorkItemProjectIDs() async throws {
        let projects = RecordingProjectResolver(
            project: makeTestProject(id: 42)
        )
        let resolver =
            GitLabDeepLinkRouteResolver(
                projectLoader: projects,
                pipelineLoader:
                    RecordingPipelineLoader()
            )

        let issue = try await resolver.resolve(
            .issue(
                pathWithNamespace:
                    "group/project",
                iid: 7
            )
        )
        let mergeRequest =
            try await resolver.resolve(
                .mergeRequest(
                    pathWithNamespace:
                        "group/project",
                    iid: 8
                )
            )
        let pipeline =
            try await resolver.resolve(
                .pipeline(
                    pathWithNamespace:
                        "group/project",
                    pipelineID: 9
                )
            )

        #expect(
            issue == .issue(
                GitLabIssueRoute(
                    projectID: 42,
                    issueIID: 7
                )
            )
        )
        #expect(
            mergeRequest == .mergeRequest(
                GitLabMergeRequestRoute(
                    projectID: 42,
                    mergeRequestIID: 8
                )
            )
        )
        #expect(
            pipeline == .pipeline(
                GitLabPipelineRoute(
                    projectID: 42,
                    pipelineID: 9
                )!
            )
        )
        #expect(
            await projects.paths
                == [
                    "group/project",
                    "group/project",
                    "group/project",
                ]
        )
    }

    @Test("Resolves a job link to the pipeline with a job focus")
    func resolvesJobDeepLink() async throws {
        let projects = RecordingProjectResolver(
            project: makeTestProject(id: 42)
        )
        let jobJSON = """
            {
              "id": 18239677668,
              "name": "ios-tests",
              "stage": "test",
              "status": "failed",
              "pipeline": {
                "id": 501,
                "project_id": 42
              }
            }
            """
        let loader = RecordingPipelineLoader(
            job: try RecordingPipelineLoader
                .decodeJob(jobJSON)
        )
        let resolver = GitLabDeepLinkRouteResolver(
            projectLoader: projects,
            pipelineLoader: loader
        )

        let route = try await resolver.resolve(
            .job(
                pathWithNamespace:
                    "group/project",
                jobID: 18239677668
            )
        )

        #expect(
            route == .pipeline(
                GitLabPipelineRoute(
                    projectID: 42,
                    pipelineID: 501,
                    focusJobID: 18239677668
                )!
            )
        )
        let requested = await loader.requestedJobs
        #expect(
            requested.map(\.jobID)
                == [18239677668]
        )
        #expect(
            requested.map(\.projectID) == [42]
        )
    }

    @Test("Resolves a repository file with project metadata")
    func resolvesRepositoryFile() async throws {
        let project = makeTestProject(
            id: 42,
            webURL: try #require(
                URL(
                    string:
                        "https://gitlab.example.com/group/project"
                )
            )
        )
        let projects = RecordingProjectResolver(
            project: project
        )
        let resolver = GitLabDeepLinkRouteResolver(
            projectLoader: projects,
            pipelineLoader:
                RecordingPipelineLoader()
        )

        let route = try await resolver.resolve(
            .repositoryFile(
                pathWithNamespace:
                    "group/project",
                ref: "main",
                path: "docs/CONTRIBUTING.md"
            )
        )

        #expect(
            route == .repositoryFile(
                RepositoryFileRoute(
                    projectID: 42,
                    projectWebURL:
                        project.safeWebURL,
                    ref: "main",
                    path: "docs/CONTRIBUTING.md",
                    blobID: nil
                )
            )
        )
        #expect(
            await projects.paths
                == ["group/project"]
        )
    }
}

private actor RecordingProjectResolver:
    ProjectResolving
{
    let project: Project
    private(set) var paths: [String] = []

    init(
        project: Project =
            makeTestProject()
    ) {
        self.project = project
    }

    func loadProject(
        pathWithNamespace: String
    ) async throws(GitLabSessionClientError)
        -> Project
    {
        paths.append(pathWithNamespace)
        return project
    }
}

private actor RecordingPipelineLoader:
    GitLabPipelineLoading
{
    var job: GitLabPipelineJob?
    private(set) var requestedJobs:
        [(projectID: Int, jobID: Int)] = []

    init(job: GitLabPipelineJob? = nil) {
        self.job = job
    }

    func loadMergeRequestPipelinesPage(
        at route: GitLabMergeRequestRoute,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabPipeline>
    {
        fatalError("Not used in these tests")
    }

    func loadMergeRequestPipelinesFirstPage(
        at route: GitLabMergeRequestRoute,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onPage: @escaping @Sendable (
            GitLabResourcePageEvent<GitLabPipeline>
        ) async -> Void
    ) async throws(GitLabSessionClientError) {
        fatalError("Not used in these tests")
    }

    func loadPipeline(
        at route: GitLabPipelineRoute,
        cacheLifetime: GitLabPipelineCacheLifetime,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onResponse: @escaping @Sendable (
            GitLabAPIResponseEvent<GitLabPipeline>
        ) async -> Void
    ) async throws(GitLabSessionClientError) {
        fatalError("Not used in these tests")
    }

    func loadPipelineJobsPage(
        at route: GitLabPipelineRoute,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<GitLabPipelineJob>
    {
        fatalError("Not used in these tests")
    }

    func loadPipelineJobsFirstPage(
        at route: GitLabPipelineRoute,
        cacheLifetime: GitLabPipelineCacheLifetime,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onPage: @escaping @Sendable (
            GitLabResourcePageEvent<GitLabPipelineJob>
        ) async -> Void
    ) async throws(GitLabSessionClientError) {
        fatalError("Not used in these tests")
    }

    func loadPipelineTriggerJobsPage(
        at route: GitLabPipelineRoute,
        capability: GitLabPipelineTriggerJobsCapability,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabPipelineTriggerJobsPage
    {
        fatalError("Not used in these tests")
    }

    func loadPipelineTriggerJobsFirstPage(
        at route: GitLabPipelineRoute,
        capability: GitLabPipelineTriggerJobsCapability,
        cacheLifetime: GitLabPipelineCacheLifetime,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onPage: @escaping @Sendable (
            GitLabResourcePageEvent<GitLabPipelineTriggerJob>
        ) async -> Void
    ) async throws(GitLabSessionClientError)
        -> GitLabPipelineTriggerJobsCapability
    {
        fatalError("Not used in these tests")
    }

    func loadPipelineTestReport(
        at route: GitLabPipelineRoute
    ) async throws(GitLabSessionClientError)
        -> GitLabPipelineTestReport
    {
        fatalError("Not used in these tests")
    }

    func loadJob(
        projectID: Int,
        jobID: Int
    ) async throws(GitLabSessionClientError)
        -> GitLabPipelineJob
    {
        requestedJobs.append((projectID, jobID))
        guard let job else {
            throw .api(.notFound)
        }
        return job
    }

    static func decodeJob(
        _ json: String
    ) throws -> GitLabPipelineJob {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(
            GitLabPipelineJob.self,
            from: Data(json.utf8)
        )
    }
}
