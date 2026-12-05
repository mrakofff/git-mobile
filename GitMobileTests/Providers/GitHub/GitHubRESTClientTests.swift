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

    @Test("A second GET revalidates with If-None-Match and serves the cached body on 304")
    func conditionalRevalidation() async throws {
        let cache = GitHubRESTResponseCache()
        let transport = GitHubStubTransport(
            responses: [
                .response(
                    Data(#"{"login":"octocat","id":1}"#.utf8),
                    try makeHTTPResponse(
                        statusCode: 200,
                        headers: ["ETag": #""v1""#]
                    )
                ),
                .response(Data(), try makeHTTPResponse(statusCode: 304)),
            ]
        )
        let client = makeClient(
            transport: transport,
            cache: cache
        )

        let first = try await client.send(
            GitHubRESTRequest<TestUser>.json(path: "user")
        )
        #expect(first == TestUser(login: "octocat", id: 1))

        let second = try await client.send(
            GitHubRESTRequest<TestUser>.json(path: "user")
        )
        #expect(second == TestUser(login: "octocat", id: 1))

        let requests = await transport.requests
        #expect(requests.count == 2)
        #expect(requests.first?.value(forHTTPHeaderField: "If-None-Match") == nil)
        #expect(
            requests.last?.value(forHTTPHeaderField: "If-None-Match") == #""v1""#
        )
    }

    @Test("A GET without a cached entry goes out unconditional")
    func firstGetIsUnconditional() async throws {
        let transport = GitHubStubTransport(
            outcome: .response(
                Data("[]".utf8),
                try makeHTTPResponse(statusCode: 200)
            )
        )
        let client = makeClient(
            transport: transport,
            cache: GitHubRESTResponseCache()
        )

        _ = try await client.send(
            GitHubRESTRequest<[TestUser]>.json(path: "user/repos")
        )

        let request = await transport.lastRequest
        #expect(request?.value(forHTTPHeaderField: "If-None-Match") == nil)
    }

    @Test("A 304 without a cached body surfaces as invalid response")
    func unexpected304IsInvalidResponse() async throws {
        let client = makeClient(
            outcome: .response(Data(), try makeHTTPResponse(statusCode: 304))
        )

        await #expect(throws: GitHubRESTClientError.invalidResponse) {
            try await client.send(
                GitHubRESTRequest<TestUser>.json(path: "user")
            )
        }
    }

    @Test("The same endpoint on different pages caches separately")
    func paginationPagesCacheSeparately() async throws {
        let cache = GitHubRESTResponseCache()
        let transport = GitHubStubTransport(
            responses: [
                .response(
                    Data("[1,2]".utf8),
                    try makeHTTPResponse(
                        statusCode: 200,
                        headers: [
                            "ETag": #""p1""#,
                            "Link": #"<https://api.github.com/repos/o/r/issues?page=2>; rel="next""#,
                        ]
                    )
                ),
                .response(
                    Data("[3]".utf8),
                    try makeHTTPResponse(
                        statusCode: 200,
                        headers: ["ETag": #""p2""#]
                    )
                ),
                // Page 1 revalidates (304); page 2 must still be fetched.
                .response(
                    Data(),
                    try makeHTTPResponse(statusCode: 304)
                ),
                .response(
                    Data("[3]".utf8),
                    try makeHTTPResponse(statusCode: 200)
                ),
            ]
        )
        let client = makeClient(
            transport: transport,
            cache: cache
        )

        let first = try await client.sendRaw(
            GitHubRESTRequest<[Int]>.json(
                path: "repos/o/r/issues",
                query: [("per_page", "2")]
            )
        )
        #expect(first.nextPageURL != nil)
        _ = try await client.sendRaw(
            GitHubRESTRequest<[Int]>.json(
                path: "repos/o/r/issues?page=2&per_page=2"
            )
        )

        // Back to page 1: 304 serves the cached body; page 2 has its
        // own entry and its own validator.
        let page1 = try await client.sendRaw(
            GitHubRESTRequest<[Int]>.json(
                path: "repos/o/r/issues",
                query: [("per_page", "2")]
            )
        )
        #expect(page1.statusCode == 304)
        let page2 = try await client.sendRaw(
            GitHubRESTRequest<[Int]>.json(
                path: "repos/o/r/issues?page=2&per_page=2"
            )
        )
        #expect(page2.statusCode == 200)

        let requests = await transport.requests
        #expect(
            requests[2].value(forHTTPHeaderField: "If-None-Match") == #""p1""#
        )
        #expect(
            requests[3].value(forHTTPHeaderField: "If-None-Match") == #""p2""#
        )
    }

    @Test("A write never carries a validator")
    func writesAreNeverConditional() async throws {
        let cache = GitHubRESTResponseCache()
        cache.store(
            GitHubRESTResponseCache.Entry(
                entityTag: #""v1""#,
                body: Data()
            ),
            for: "https://api.github.com/user/starred/octo/hello|application/vnd.github+json"
        )
        let transport = GitHubStubTransport(
            outcome: .response(Data(), try makeHTTPResponse(statusCode: 204))
        )
        let client = makeClient(
            transport: transport,
            cache: cache
        )

        try await client.send(
            GitHubRESTRequest<Void>.action(
                method: .delete,
                path: "user/starred/octo/hello"
            )
        )

        let request = await transport.lastRequest
        #expect(request?.value(forHTTPHeaderField: "If-None-Match") == nil)
    }

    @Test("A 401/403 response drops the stale cache entry")
    func authFailureDropsCacheEntry() async throws {
        let cache = GitHubRESTResponseCache()
        cache.store(
            GitHubRESTResponseCache.Entry(
                entityTag: #""v1""#,
                body: Data(#"{"login":"octocat","id":1}"#.utf8)
            ),
            for: "https://api.github.com/user|application/vnd.github+json"
        )
        let cacheKey =
            "https://api.github.com/user|application/vnd.github+json"
        let transport = GitHubStubTransport(
            outcome: .response(
                Data(#"{"message":"Bad credentials"}"#.utf8),
                try makeHTTPResponse(statusCode: 401)
            )
        )
        let client = makeClient(
            transport: transport,
            cache: cache
        )

        await #expect(throws: GitHubRESTClientError.unauthenticated) {
            try await client.send(
                GitHubRESTRequest<TestUser>.json(path: "user")
            )
        }

        // The conditional first attempt went out with the validator,
        // and the failed response dropped the stale entry.
        let requests = await transport.requests
        #expect(requests.last?.value(forHTTPHeaderField: "If-None-Match") == #""v1""#)
        #expect(cache.entry(matching: cacheKey) == nil)
    }

    @Test("The shared cache survives client instances (across launches)")
    func cacheOutlivesClient() async throws {
        let cache = GitHubRESTResponseCache()
        let body = Data(#"{"login":"octocat","id":1}"#.utf8)
        let firstTransport = GitHubStubTransport(
            outcome: .response(
                body,
                try makeHTTPResponse(
                    statusCode: 200,
                    headers: ["ETag": #""v1""#]
                )
            )
        )
        _ = try await makeClient(
            transport: firstTransport,
            cache: cache
        ).send(
            GitHubRESTRequest<TestUser>.json(path: "user")
        )

        // A "relaunched" client: fresh instance, same cache.
        let secondTransport = GitHubStubTransport(
            outcome: .response(Data(), try makeHTTPResponse(statusCode: 304))
        )
        let user = try await makeClient(
            transport: secondTransport,
            cache: cache
        ).send(
            GitHubRESTRequest<TestUser>.json(path: "user")
        )

        #expect(user == TestUser(login: "octocat", id: 1))
        let request = await secondTransport.lastRequest
        #expect(request?.value(forHTTPHeaderField: "If-None-Match") == #""v1""#)
    }

    @Test("The cache evicts the least recently used entry past its limit")
    func cacheEvictsLeastRecentlyUsed() {
        let cache = GitHubRESTResponseCache()
        let entry = GitHubRESTResponseCache.Entry(
            entityTag: #""v1""#,
            body: Data()
        )
        for index in 0..<64 {
            cache.store(entry, for: "key-\(index)")
        }
        _ = cache.entry(matching: "key-0")
        cache.store(entry, for: "key-64")

        #expect(cache.entry(matching: "key-0") != nil)
        #expect(cache.entry(matching: "key-1") == nil)
        #expect(cache.entry(matching: "key-64") != nil)
    }

    @Test("Cache entries do not mix across GitHub hosts")
    func cacheIsHostScoped() async throws {
        let cache = GitHubRESTResponseCache()
        let transport = GitHubStubTransport(
            outcome: .response(
                Data(#"{"login":"octocat","id":1}"#.utf8),
                try makeHTTPResponse(
                    statusCode: 200,
                    headers: ["ETag": #""v1""#]
                )
            )
        )
        let cloudClient = makeClient(
            transport: transport,
            cache: cache
        )
        let enterpriseClient = GitHubRESTClient(
            host: try GitHubHost("https://github.example.com"),
            authorization: .personalAccessToken("pat-secret"),
            transport: transport,
            responseCache: cache
        )

        _ = try await cloudClient.send(
            GitHubRESTRequest<TestUser>.json(path: "user")
        )

        // The enterprise client finds no entry for its own host, so
        // its first GET carries no validator.
        _ = try await enterpriseClient.send(
            GitHubRESTRequest<TestUser>.json(path: "user")
        )

        let requests = await transport.requests
        #expect(requests.count == 2)
        #expect(requests.last?.url?.host == "github.example.com")
        #expect(requests.last?.value(forHTTPHeaderField: "If-None-Match") == nil)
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
        transport: GitHubStubTransport,
        cache: GitHubRESTResponseCache = .shared
    ) -> GitHubRESTClient<GitHubStubTransport> {
        GitHubRESTClient(
            host: GitHubHost.cloud,
            authorization: .personalAccessToken("pat-secret"),
            transport: transport,
            responseCache: cache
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
        case response(Data, URLResponse)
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
            case let .response(data, response):
                return (data, response)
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

