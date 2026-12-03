import Foundation

/// A project hook as listed by `GET /projects/:id/hooks`. Tolerant
/// reader: only what the relay hook needs.
nonisolated struct GitLabProjectHook: Decodable, Equatable, Sendable {
    let id: Int
    let url: String?
}

nonisolated enum GitLabWebhookEndpoints {
    static func list(
        projectID: Int
    ) -> GitLabAPIRequest<[GitLabProjectHook]> {
        .get(
            requires: .read,
            path: ["projects", String(projectID), "hooks"],
            query: [URLQueryItem(name: "per_page", value: "100")]
        )
    }

    /// `POST /projects/:id/hooks`: pipeline events only (GitLab
    /// defaults `push_events` to on, so it is switched off), the relay
    /// token as the secret token sent back in `X-Gitlab-Token`.
    static func create(
        projectID: Int,
        url: URL,
        token: String
    ) throws -> GitLabAPIRequest<GitLabProjectHook> {
        struct Body: Encodable, Sendable {
            let url: String
            let token: String
            let pipelineEvents = true
            let pushEvents = false
            let enableSSLVerification = true

            enum CodingKeys: String, CodingKey {
                case url, token
                case pipelineEvents = "pipeline_events"
                case pushEvents = "push_events"
                case enableSSLVerification = "enable_ssl_verification"
            }
        }
        return try .post(
            requires: .write,
            path: ["projects", String(projectID), "hooks"],
            body: Body(url: url.absoluteString, token: token)
        )
    }

    static func delete(
        projectID: Int,
        hookID: Int
    ) -> GitLabAPIRequest<GitLabEmptyResponse> {
        .delete(
            requires: .write,
            path: [
                "projects", String(projectID), "hooks", String(hookID),
            ]
        )
    }
}

/// Creates and removes the GitLab project hook that feeds the relay.
/// Needs Maintainer (or Owner) on the project; without it GitLab
/// answers 403/404 and the caller stays local.
nonisolated struct GitLabWebhookService: PipelineWebhookManaging {
    private let client: any GitLabSessionRequestSending
    let scope: String

    init(
        client: any GitLabSessionRequestSending,
        apiBaseURL: URL
    ) {
        self.client = client
        scope = apiBaseURL.absoluteString
    }

    func ensureHook(
        for target: RelayLiveActivityRegistration.Target,
        hookURL: URL,
        secret: String
    ) async throws -> String {
        guard case let .gitlab(projectID, _) = target else {
            throw PipelineWebhookError.unsupportedTarget
        }
        let existing = try await client.send(
            GitLabWebhookEndpoints.list(projectID: projectID)
        )
        if let hook = existing.first(where: {
            $0.url == hookURL.absoluteString
        }) {
            RelayLog.log("webhook gitlab project=\(projectID) existing hook=\(hook.id)")
            return String(hook.id)
        }
        RelayLog.log(
            "webhook gitlab project=\(projectID) none among \(existing.count), creating"
        )
        let created = try await client.send(
            GitLabWebhookEndpoints.create(
                projectID: projectID,
                url: hookURL,
                token: secret
            )
        )
        RelayLog.log("webhook gitlab project=\(projectID) created hook=\(created.id)")
        return String(created.id)
    }

    func removeHook(
        for target: RelayLiveActivityRegistration.Target,
        hookID: String
    ) async throws {
        guard
            case let .gitlab(projectID, _) = target,
            let id = Int(hookID)
        else {
            throw PipelineWebhookError.unsupportedTarget
        }
        _ = try await client.send(
            GitLabWebhookEndpoints.delete(projectID: projectID, hookID: id)
        )
    }
}
