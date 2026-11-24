import Foundation

// Request plumbing shared by the issue write adapters. GitHub answers
// writes with the changed object, so JSON in and JSON out is the common
// case; the no-content variant covers DELETE.
// https://docs.github.com/en/rest/issues

nonisolated extension GitHubRESTClient {
    @concurrent
    func getJSON<Response: Decodable & Sendable>(
        path: String
    ) async throws(ProviderError) -> Response {
        do {
            return try await send(
                GitHubRESTRequest<Response>.json(path: path)
            )
        } catch {
            throw .github(error)
        }
    }

    @concurrent
    func sendJSON<Response: Decodable & Sendable>(
        _ method: GitHubRESTRequest<Response>.Method,
        path: String,
        body: some Encodable & Sendable
    ) async throws(ProviderError) -> Response {
        let data: Data
        do {
            data = try JSONEncoder().encode(body)
        } catch {
            throw .github(.invalidRequest("request body"))
        }
        do {
            return try await send(
                GitHubRESTRequest<Response>(
                    method: method,
                    path: path,
                    acceptHeader: "application/vnd.github+json",
                    body: data
                ) {
                    try JSONDecoder.withGitHubDates()
                        .decode(Response.self, from: $0)
                }
            )
        } catch {
            throw .github(error)
        }
    }

    @concurrent
    func sendJSONBody(
        _ method: GitHubRESTRequest<Void>.Method,
        path: String,
        body: some Encodable & Sendable
    ) async throws(ProviderError) {
        let data: Data
        do {
            data = try JSONEncoder().encode(body)
        } catch {
            throw .github(.invalidRequest("request body"))
        }
        do {
            try await send(
                GitHubRESTRequest<Void>(
                    method: method,
                    path: path,
                    acceptHeader: "application/vnd.github+json",
                    body: data
                ) { _ in }
            )
        } catch {
            throw .github(error)
        }
    }

    @concurrent
    func sendNoContent(
        _ method: GitHubRESTRequest<Void>.Method,
        path: String
    ) async throws(ProviderError) {
        do {
            try await send(
                GitHubRESTRequest<Void>.action(
                    method: method,
                    path: path
                )
            )
        } catch {
            throw .github(error)
        }
    }
}

/// `PATCH …/issues/{n}` body. Nil fields are omitted, so a title-only
/// edit leaves the description and the state untouched.
nonisolated struct GitHubIssueUpdateBody: Encodable, Sendable {
    var title: String?
    var body: String?
    var state: String?
    var stateReason: String?

    private enum CodingKeys: String, CodingKey {
        case title
        case body
        case state
        case stateReason = "state_reason"
    }
}

/// `POST …/issues` body.
nonisolated struct GitHubIssueCreateBody: Encodable, Sendable {
    let title: String
    let body: String
    let labels: [String]
    let milestone: Int?
}

/// `POST …/issues/{n}/reactions` body: a GitHub reaction content name.
nonisolated struct GitHubReactionCreateBody: Encodable, Sendable {
    let content: String
}
