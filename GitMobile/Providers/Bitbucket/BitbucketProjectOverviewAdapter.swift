import Foundation

/// Counters of the project card. Bitbucket has no language breakdown,
/// open merge request counter or pipelines in this horizon, so those
/// answer "nothing" instead of failing; branch and tag counts come from
/// the `size` of a one-item list page.
nonisolated struct BitbucketProjectOverviewLoaderAdapter<
    Transport: HTTPTransport
>:
    ProjectOverviewLoading,
    Sendable
{
    private let client: BitbucketRESTClient<Transport>
    private let resolver: BitbucketRepositoryPathResolver

    init(
        client: BitbucketRESTClient<Transport>,
        resolver: BitbucketRepositoryPathResolver
    ) {
        self.client = client
        self.resolver = resolver
    }

    @concurrent
    func loadLanguages(
        projectID: Int
    ) async throws(ProviderError) -> [GitLabProjectLanguage] {
        []
    }

    @concurrent
    func loadOpenMergeRequestCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        nil
    }

    @concurrent
    func loadBranchCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        let repositoryPath = try repositoryPath(projectID: projectID)
        do {
            return try await client.send(
                BitbucketRepositoryEndpoint.branchCount(
                    repositoryPath: repositoryPath
                )
            ).size
        } catch {
            throw .bitbucket(error)
        }
    }

    @concurrent
    func loadTagCount(
        projectID: Int
    ) async throws(ProviderError) -> Int? {
        let repositoryPath = try repositoryPath(projectID: projectID)
        do {
            return try await client.send(
                BitbucketRepositoryEndpoint.tagCount(
                    repositoryPath: repositoryPath
                )
            ).size
        } catch {
            throw .bitbucket(error)
        }
    }

    @concurrent
    func loadLatestPipeline(
        projectID: Int
    ) async throws(ProviderError) -> GitLabPipeline? {
        nil
    }

    @concurrent
    func loadPipelinesPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(ProviderError) -> ResourcePage<GitLabPipeline> {
        ResourcePage(items: [], nextPageURL: nil)
    }

    private func repositoryPath(
        projectID: Int
    ) throws(ProviderError) -> String {
        guard let path = resolver.path(projectID: projectID) else {
            throw BitbucketUnavailableService.unavailable()
        }
        return path
    }
}
