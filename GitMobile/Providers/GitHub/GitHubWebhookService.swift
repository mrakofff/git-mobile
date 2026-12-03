import Foundation

/// A repository hook as listed by `GET /repos/:o/:r/hooks`. Tolerant
/// reader: only what the relay hook needs.
nonisolated struct GitHubRepositoryHook: Decodable, Equatable, Sendable {
    struct Config: Decodable, Equatable, Sendable {
        let url: String?
    }

    let id: Int
    let config: Config?
}

/// `POST /repos/:o/:r/hooks` body: the two Actions events, JSON
/// payloads, TLS verification on.
private nonisolated struct GitHubRepositoryHookBody: Encodable {
    struct Config: Encodable {
        let url: String
        let contentType = "json"
        let secret: String
        let insecureSSL = "0"

        enum CodingKeys: String, CodingKey {
            case url, secret
            case contentType = "content_type"
            case insecureSSL = "insecure_ssl"
        }
    }

    let name = "web"
    let active = true
    let events = ["workflow_run", "workflow_job"]
    let config: Config
}

/// Creates and removes the GitHub repository webhook that feeds the
/// relay: `workflow_run` (run status) + `workflow_job` (job status), JSON
/// payloads signed with the relay token as the secret. Needs admin
/// access to the repository; without it GitHub answers 403/404 and the
/// caller stays local.
nonisolated struct GitHubWebhookService<
    Transport: GitLabHTTPTransport
>: PipelineWebhookManaging {
    private let client: GitHubRESTClient<Transport>
    let scope: String

    init(client: GitHubRESTClient<Transport>) {
        self.client = client
        scope = client.apiBaseURL.absoluteString
    }

    func ensureHook(
        for target: RelayLiveActivityRegistration.Target,
        hookURL: URL,
        secret: String
    ) async throws -> String {
        guard case let .github(owner, repo, _) = target else {
            throw PipelineWebhookError.unsupportedTarget
        }
        let path = "repos/\(owner)/\(repo)/hooks"
        let existing = try await client.send(
            GitHubRESTRequest<[GitHubRepositoryHook]>.json(
                path: path,
                query: [(key: "per_page", value: "100")]
            )
        )
        if let hook = existing.first(where: {
            $0.config?.url == hookURL.absoluteString
        }) {
            RelayLog.log("webhook github \(owner)/\(repo) existing hook=\(hook.id)")
            return String(hook.id)
        }
        RelayLog.log(
            "webhook github \(owner)/\(repo) none among \(existing.count), creating"
        )
        let created = try await client.send(
            Self.createRequest(
                path: path,
                hookURL: hookURL,
                secret: secret
            )
        )
        RelayLog.log("webhook github \(owner)/\(repo) created hook=\(created.id)")
        return String(created.id)
    }

    func removeHook(
        for target: RelayLiveActivityRegistration.Target,
        hookID: String
    ) async throws {
        guard case let .github(owner, repo, _) = target else {
            throw PipelineWebhookError.unsupportedTarget
        }
        try await client.send(
            GitHubRESTRequest<Void>.action(
                method: .delete,
                path: "repos/\(owner)/\(repo)/hooks/\(hookID)"
            )
        )
    }

    static func createRequest(
        path: String,
        hookURL: URL,
        secret: String
    ) throws -> GitHubRESTRequest<GitHubRepositoryHook> {
        let body = try JSONEncoder().encode(
            GitHubRepositoryHookBody(
                config: .init(url: hookURL.absoluteString, secret: secret)
            )
        )
        return GitHubRESTRequest(
            method: .post,
            path: path,
            acceptHeader: "application/vnd.github+json",
            body: body
        ) { data in
            try JSONDecoder().decode(GitHubRepositoryHook.self, from: data)
        }
    }
}
