import Foundation
import Testing
@testable import GitMobile

@Suite("GitHub REST client")
struct GitHubRESTClientTests {
    private nonisolated struct TestUser: Decodable, Equatable, Sendable {
        let login: String
        let id: Int
    }

    private nonisolated struct TestDate: Decodable, Equatable, Sendable {
        let createdAt: Date

        enum CodingKeys: String, CodingKey {
            case createdAt = "created_at"
        }
    }

    @Test("Decodes JSON and supplies Bearer auth and version headers")
    func sendsBearerAndVersion() async throws {
        let transport = GitHubStubTransport(
            outcome: .response(
                Data(#"{"login":"octocat","id":1}"#.utf8),
                try makeHTTPResponse(statusCode: 200)
            )
        )
        let client = makeClient(transport: transport)

        let user = try await client.send(
            GitHubRESTRequest<TestUser>.json(path: "user")
        )

        #expect(user == TestUser(login: "octocat", id: 1))

        let request = await transport.lastRequest
        #expect(request?.value(forHTTPHeaderField: "Authorization") == "Bearer pat-secret")
        #expect(
            request?.value(forHTTPHeaderField: "X-GitHub-Api-Version") == "2022-11-28"
        )
        #expect(
            request?.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json"
        )
        #expect(request?.url?.absoluteString == "https://api.github.com/user")
    }

    @Test("Decodes fractional and plain ISO-8601 dates")
    func decodesDates() async throws {
        let fractional = try await decodeDate(
            #"{"created_at":"2026-07-27T16:12:45.123Z"}"#
        )
        #expect(
            abs(fractional.timeIntervalSince1970 - 1_785_168_765.123) < 0.001
        )

        let plain = try await decodeDate(
            #"{"created_at":"2026-01-01T00:00:00Z"}"#
        )
        #expect(plain.timeIntervalSince1970 == 1_767_225_600)
    }

    @Test("Maps 401 to unauthenticated")
    func maps401() async throws {
        let client = makeClient(
            outcome: .response(
                Data(#"{"message":"Bad credentials"}"#.utf8),
                try makeHTTPResponse(statusCode: 401)
            )
        )

        await #expect(throws: GitHubRESTClientError.unauthenticated) {
            try await client.send(
                GitHubRESTRequest<TestUser>.json(path: "user")
            )
        }
    }

    @Test("Retries a 401 GET once with the refreshed authorization")
    func retries401WithRefreshedAuthorization() async throws {
        let transport = GitHubStubTransport(
            responses: [
                .unauthorized,
                .user,
            ]
        )
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .oauth("ghu_expired"),
            transport: transport,
            refreshAuthorization: { .oauth("ghu_rotated") }
        )

        let user = try await client.send(
            GitHubRESTRequest<TestUser>.json(path: "user")
        )

        #expect(user == TestUser(login: "octocat", id: 1))

        let requests = await transport.requests
        #expect(requests.count == 2)
        #expect(
            requests.first?.value(forHTTPHeaderField: "Authorization")
                == "Bearer ghu_expired"
        )
        #expect(
            requests.last?.value(forHTTPHeaderField: "Authorization")
                == "Bearer ghu_rotated"
        )
    }

    @Test("A 401 write is not replayed after a refresh")
    func doesNotReplay401Write() async throws {
        let transport = GitHubStubTransport(responses: [.unauthorized])
        let refreshCounter = RequestCounter()
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .oauth("ghu_expired"),
            transport: transport,
            refreshAuthorization: {
                await refreshCounter.increment()
                return .oauth("ghu_rotated")
            }
        )

        await #expect(throws: GitHubRESTClientError.unauthenticated) {
            try await client.send(
                GitHubRESTRequest<Void>.action(
                    path: "repos/octo/hello/actions/runs/1/rerun"
                )
            )
        }
        #expect(await transport.requestCount == 1)
        #expect(await refreshCounter.count == 0)
    }

    @Test("A 401 on an unrefreshable session surfaces unchanged")
    func surfaces401WithoutRefresh() async throws {
        let transport = GitHubStubTransport(responses: [.unauthorized])
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .oauth("ghu_expired"),
            transport: transport,
            refreshAuthorization: { nil }
        )

        await #expect(throws: GitHubRESTClientError.unauthenticated) {
            try await client.send(
                GitHubRESTRequest<TestUser>.json(path: "user")
            )
        }
        #expect(await transport.requestCount == 1)
    }

    @Test("Refresh is attempted at most once per request")
    func refreshesOnlyOncePerRequest() async throws {
        let transport = GitHubStubTransport(
            responses: [.unauthorized, .unauthorized]
        )
        let client = GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .oauth("ghu_expired"),
            transport: transport,
            refreshAuthorization: { .oauth("ghu_rotated") }
        )

        await #expect(throws: GitHubRESTClientError.unauthenticated) {
            try await client.send(
                GitHubRESTRequest<TestUser>.json(path: "user")
            )
        }
        let requests = await transport.requests
        #expect(requests.count == 2)
        #expect(
            requests.last?.value(forHTTPHeaderField: "Authorization")
                == "Bearer ghu_rotated"
        )
    }

    @Test("Maps plain 403 to forbidden")
    func maps403Forbidden() async throws {
        let client = makeClient(
            outcome: .response(
                Data(#"{"message":"Forbidden"}"#.utf8),
                try makeHTTPResponse(statusCode: 403)
            )
        )

        await #expect(throws: GitHubRESTClientError.forbidden) {
            try await client.send(
                GitHubRESTRequest<TestUser>.json(path: "user")
            )
        }
    }

    @Test("Maps exhausted rate limit 403 to rateLimited with Retry-After")
    func mapsRateLimit() async throws {
        let client = makeClient(
            outcome: .response(
                Data(#"{"message":"API rate limit exceeded"}"#.utf8),
                try makeHTTPResponse(
                    statusCode: 403,
                    headers: [
                        "X-RateLimit-Remaining": "0",
                        "Retry-After": "120",
                    ]
                )
            )
        )

        do {
            _ = try await client.send(
                GitHubRESTRequest<TestUser>.json(path: "user")
            )
            Issue.record("Expected rate limit error")
        } catch let error as GitHubRESTClientError {
            #expect(
                error == .rateLimited(retryAfterSeconds: 120)
            )
        }
    }

    @Test("Maps 404 to notFound")
    func maps404() async throws {
        let client = makeClient(
            outcome: .response(
                Data(#"{"message":"Not Found"}"#.utf8),
                try makeHTTPResponse(statusCode: 404)
            )
        )

        await #expect(throws: GitHubRESTClientError.notFound) {
            try await client.send(
                GitHubRESTRequest<TestUser>.json(path: "user")
            )
        }
    }

    @Test("Parses the Link header rel=next page URL")
    func parsesLinkNext() async throws {
        let nextURLString = "https://api.github.com/user/repos?per_page=30&page=2"
        let client = makeClient(
            outcome: .response(
                Data("[]".utf8),
                try makeHTTPResponse(
                    statusCode: 200,
                    headers: [
                        "Link": #"<\#(nextURLString)>; rel="next", <https://api.github.com/user/repos?per_page=30&page=1>; rel="prev""#
                    ]
                )
            )
        )

        let raw = try await client.sendRaw(
            GitHubRESTRequest<[TestUser]>.json(path: "user/repos")
        )

        #expect(raw.nextPageURL?.absoluteString == nextURLString)
    }

    @Test("Returns nil next page without a Link header")
    func noNextWithoutLink() async throws {
        let client = makeClient(
            outcome: .response(
                Data("[]".utf8),
                try makeHTTPResponse(statusCode: 200)
            )
        )

        let raw = try await client.sendRaw(
            GitHubRESTRequest<[TestUser]>.json(path: "user/repos")
        )

        #expect(raw.nextPageURL == nil)
    }

    @Test("Parses the Link header rel=last page number")
    func parsesLinkLastPage() async throws {
        let client = makeClient(
            outcome: .response(
                Data("[]".utf8),
                try makeHTTPResponse(
                    statusCode: 200,
                    headers: [
                        "Link": #"<https://api.github.com/repos/o/r/tags?per_page=100&page=5>; rel="next", <https://api.github.com/repos/o/r/tags?per_page=100&page=212>; rel="last""#
                    ]
                )
            )
        )

        let raw = try await client.sendRaw(
            GitHubRESTRequest<[TestUser]>.json(path: "repos/o/r/tags")
        )

        #expect(raw.lastPageNumber == 212)
    }

    @Test("Overrides the Accept header for raw media types")
    func acceptsRawMediaType() async throws {
        let transport = GitHubStubTransport(
            outcome: .response(
                Data("# readme".utf8),
                try makeHTTPResponse(statusCode: 200)
            )
        )
        let client = makeClient(transport: transport)

        let markdown = try await client.send(
            GitHubRESTRequest<String>(
                path: "repos/octo/hello/readme",
                acceptHeader: "application/vnd.github.raw"
            ) { data in
                String(decoding: data, as: UTF8.self)
            }
        )

        #expect(markdown == "# readme")
        let request = await transport.lastRequest
        #expect(
            request?.value(forHTTPHeaderField: "Accept")
                == "application/vnd.github.raw"
        )
    }

    @Test("Builds percent-encodable repo file paths and query items")
    func buildsPathsAndQuery() throws {
        let client = makeClient(
            outcome: .response(Data(), try makeHTTPResponse(statusCode: 200))
        )

        let request = try client.urlRequest(
            for: GitHubRESTRequest<Int>.json(
                path: "repos/octo/hello/contents/README.md",
                query: [("ref", "main")]
            )
        )

        #expect(
            request.url?.absoluteString
                == "https://api.github.com/repos/octo/hello/contents/README.md?ref=main"
        )
        #expect(request.httpMethod == "GET")
    }

    @Test("Sends a JSON body with the GitHub content type on write methods")
    func sendsJSONBodyOnWrites() async throws {
        let body = Data(#"{"enabled":true}"#.utf8)
        for method in [
            GitHubRESTRequest<Void>.Method.post,
            .patch,
            .put,
        ] {
            let transport = GitHubStubTransport(
                outcome: .response(
                    Data(),
                    try makeHTTPResponse(statusCode: 204)
                )
            )
            let client = makeClient(transport: transport)

            try await client.send(
                GitHubRESTRequest<Void>.action(
                    method: method,
                    path: "repos/octo/hello/actions/runs/1/rerun",
                    body: body
                )
            )

            let request = await transport.lastRequest
            #expect(request?.httpMethod == method.rawValue)
            #expect(request?.httpBody == body)
            #expect(
                request?.value(forHTTPHeaderField: "Content-Type")
                    == "application/vnd.github+json"
            )
        }
    }

    @Test("Sends DELETE without a body")
    func sendsDelete() async throws {
        let transport = GitHubStubTransport(
            outcome: .response(
                Data(),
                try makeHTTPResponse(statusCode: 204)
            )
        )
        let client = makeClient(transport: transport)

        try await client.send(
            GitHubRESTRequest<Void>.action(
                method: .delete,
                path: "user/starred/octo/hello"
            )
        )

        let request = await transport.lastRequest
        #expect(request?.httpMethod == "DELETE")
        #expect(request?.httpBody == nil)
        #expect(request?.value(forHTTPHeaderField: "Content-Type") == nil)
    }

    private func decodeDate(_ json: String) async throws -> Date {
        let client = makeClient(
            outcome: .response(
                Data(json.utf8),
                try makeHTTPResponse(statusCode: 200)
            )
        )
        let decoded = try await client.send(
            GitHubRESTRequest<TestDate>.json(path: "test")
        )
        return decoded.createdAt
    }

    private func makeClient(
        outcome: GitHubStubTransport.Outcome
    ) -> GitHubRESTClient<GitHubStubTransport> {
        makeClient(transport: GitHubStubTransport(outcome: outcome))
    }

    private func makeClient(
        transport: GitHubStubTransport
    ) -> GitHubRESTClient<GitHubStubTransport> {
        GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport
        )
    }

    private func makeHTTPResponse(
        statusCode: Int,
        headers: [String: String]? = nil
    ) throws -> HTTPURLResponse {
        let url = try #require(
            URL(string: "https://api.github.com/user")
        )

        return try #require(
            HTTPURLResponse(
                url: url,
                statusCode: statusCode,
                httpVersion: "HTTP/2",
                headerFields: headers
            )
        )
    }
}

actor RequestCounter {
    private(set) var count = 0

    func increment() {
        count += 1
    }
}

nonisolated final class GitHubStubTransport: GitLabHTTPTransport, @unchecked Sendable {
    enum Outcome: Sendable {
        case response(Data, URLResponse)
        case urlError(URLError)
        case cancellation
    }

    /// Pre-scripted responses, consumed in order; the last one
    /// repeats once the list runs out.
    enum CannedResponse: Sendable {
        case unauthorized
        case user
    }

    private let outcome: Outcome?
    private var cannedResponses: [CannedResponse]
    private(set) var requests: [URLRequest] = []

    var requestCount: Int {
        requests.count
    }

    var lastRequest: URLRequest? {
        requests.last
    }

    init(outcome: Outcome) {
        self.outcome = outcome
        self.cannedResponses = []
        self.requests = []
    }

    init(responses: [CannedResponse]) {
        self.outcome = nil
        self.cannedResponses = responses
        self.requests = []
    }

    func data(
        for request: URLRequest
    ) async throws -> (Data, URLResponse) {
        requests.append(request)

        if !cannedResponses.isEmpty {
            switch cannedResponses.removeFirst() {
            case .unauthorized:
                return (
                    Data(#"{"message":"Bad credentials"}"#.utf8),
                    try makeStubResponse(statusCode: 401)
                )
            case .user:
                return (
                    Data(#"{"login":"octocat","id":1}"#.utf8),
                    try makeStubResponse(statusCode: 200)
                )
            }
        }

        switch outcome {
        case let .response(data, response):
            return (data, response)
        case let .urlError(error):
            throw error
        case .cancellation:
            throw CancellationError()
        case nil:
            throw URLError(.unknown)
        }
    }

    private func makeStubResponse(
        statusCode: Int
    ) throws -> HTTPURLResponse {
        try #require(
            HTTPURLResponse(
                url: URL(string: "https://api.github.com/user")!,
                statusCode: statusCode,
                httpVersion: "HTTP/2",
                headerFields: nil
            )
        )
    }
}

