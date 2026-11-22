import Foundation

/// Home "Pipelines" modules for GitHub: the repositories pushed to
/// most recently, and the newest Actions runs of each. The Home model
/// merges and sorts them like GitLab pipelines.
nonisolated struct GitHubHomePipelinesLoader<
    Transport: GitLabHTTPTransport
>:
    GitLabHomePipelinesLoading,
    Sendable
{
    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>
    private let overview: GitHubProjectOverviewAdapter<Transport>

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>
    ) {
        self.client = client
        self.resolver = resolver
        overview = GitHubProjectOverviewAdapter(
            client: client,
            resolver: resolver
        )
    }

    /// `GET /user/repos?sort=pushed`: recent activity first. Archived
    /// repositories cannot start new runs and are skipped.
    @concurrent
    func loadProjects() async throws(ProviderError)
        -> [GitLabHomeProject]
    {
        let repositories: [GitHubRepository]
        do {
            repositories = try await client.send(
                GitHubRESTRequest<[GitHubRepository]>.json(
                    path: "user/repos",
                    query: [
                        ("sort", "pushed"),
                        ("per_page", "10"),
                    ]
                )
            )
        } catch {
            throw .github(error)
        }

        return repositories
            .filter { !$0.archived }
            .map { repository in
                resolver.remember(
                    repositoryID: repository.id,
                    fullPath: repository.fullName
                )
                return GitLabHomeProject(
                    id: repository.id,
                    name: repository.name,
                    nameWithNamespace: repository.fullName,
                    pathWithNamespace: repository.fullName,
                    webURL: repository.htmlURL
                )
            }
    }

    /// Runs come from the project/count form below: GitLab's endpoint
    /// value has no meaning for GitHub.
    func loadPipelines(
        _ endpoint: GitLabAPIRequest<[GitLabPipeline]>
    ) async throws(ProviderError) -> [GitLabPipeline] {
        throw GitHubUnavailableService.notFound()
    }

    /// One repository without Actions (disabled, or no access to it)
    /// must not blank the whole module, so those answer empty.
    @concurrent
    func loadPipelines(
        projectID: Int,
        perPage: Int
    ) async throws(ProviderError) -> [GitLabPipeline] {
        do {
            return try await overview.runsPage(
                projectID: projectID,
                perPage: perPage,
                after: nil
            ).items
        } catch {
            switch error {
            case .api(.notFound), .api(.forbidden):
                return []
            default:
                throw error
            }
        }
    }
}
