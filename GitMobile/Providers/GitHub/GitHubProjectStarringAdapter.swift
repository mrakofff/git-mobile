import Foundation

/// Star state over `/user/starred/{owner}/{repo}`: 204 means starred,
/// 404 means not. GitHub answers the writes with an empty 204, so the
/// repository is read back for its updated star count.
nonisolated struct GitHubProjectStarringAdapter<
    Transport: GitLabHTTPTransport
>:
    ProjectStarringServing,
    Sendable
{
    private let client: GitHubRESTClient<Transport>

    init(
        client: GitHubRESTClient<Transport>
    ) {
        self.client = client
    }

    @concurrent
    func isStarred(
        _ project: Project
    ) async throws(ProviderError) -> Bool {
        do {
            try await client.send(
                GitHubRESTRequest<Void>.action(
                    method: .get,
                    path: "user/starred/\(project.pathWithNamespace)"
                )
            )
            return true
        } catch GitHubRESTClientError.notFound {
            return false
        } catch {
            throw .github(error)
        }
    }

    @concurrent
    func setStarred(
        _ isStarred: Bool,
        for project: Project
    ) async throws(ProviderError)
        -> Project
    {
        let starPath = "user/starred/\(project.pathWithNamespace)"
        do {
            if isStarred {
                // GitHub requires Content-Length: 0 on this PUT; an empty
                // body is what sends it.
                try await client.send(
                    GitHubRESTRequest<Void>.action(
                        method: .put,
                        path: starPath,
                        body: Data()
                    )
                )
            } else {
                try await client.send(
                    GitHubRESTRequest<Void>.action(
                        method: .delete,
                        path: starPath
                    )
                )
            }

            let repository = try await client.send(
                GitHubRESTRequest<GitHubRepository>.json(
                    path: "repos/\(project.pathWithNamespace)"
                )
            )
            return Project(repository)
        } catch {
            throw .github(error)
        }
    }
}
