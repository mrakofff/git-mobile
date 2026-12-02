import Foundation
import Testing
@testable import GitMobile

@Suite("Bitbucket REST client")
struct BitbucketRESTClientTests {
    private nonisolated struct TestItem: Decodable, Equatable, Sendable {
        let name: String
    }

    private nonisolated struct TestDate: Decodable, Equatable, Sendable {
        let createdOn: Date

        enum CodingKeys: String, CodingKey {
            case createdOn = "created_on"
        }
    }

    // MARK: - Request

    @Test("Sends Bearer auth to api.bitbucket.org/2.0")
    func sendsBearerToAPIHost() async throws {
        let transport = BitbucketStubTransport(
            .response(
                Data(#"{"name":"alpha"}"#.utf8),
                try makeHTTPResponse(statusCode: 200)
            )
        )
        let client = makeClient(transport: transport)

        let item = try await client.send(
            BitbucketRESTRequest<TestItem>.json(path: "user")
        )

        #expect(item == TestItem(name: "alpha"))

        let request = try #require(transport.lastRequest)
        #expect(
            request.value(forHTTPHeaderField: "Authorization")
                == "Bearer bb-secret"
        )
        #expect(
            request.value(forHTTPHeaderField: "Accept")
                == "application/json"
        )
        #expect(request.httpMethod == "GET")
        #expect(
            request.url?.absoluteString
                == "https://api.bitbucket.org/2.0/user"
        )
    }

    @Test("Builds paths, keeps the trailing slash and encodes the query")
    func buildsPathsAndQuery() throws {
        let client = makeClient(
            transport: BitbucketStubTransport(
                .response(Data(), try makeHTTPResponse(statusCode: 200))
            )
        )

        let root = try client.urlRequest(
            for: BitbucketRESTRequest<TestItem>.json(
                path: "repositories/ws/repo/src/main/",
                query: [("pagelen", "100")]
            )
        )
        #expect(
            root.url?.absoluteString
                == "https://api.bitbucket.org/2.0/repositories/ws/repo/src/main/?pagelen=100"
        )

        let file = try client.urlRequest(
            for: BitbucketRESTRequest<TestItem>.json(
                path: "repositories/ws/repo/src/main/my file.txt",
                query: [("q", #"name ~ "a+b""#)]
            )
        )
        let url = try #require(file.url?.absoluteString)
        #expect(url.contains("/src/main/my%20file.txt"))
        #expect(url.contains("%2B"))
        #expect(!url.contains("+"))
    }

    // MARK: - Pagination

    @Test("Follows the next URL across two pages without building page=N")
    func followsNextAcrossTwoPages() async throws {
        let nextURLString =
            "https://api.bitbucket.org/2.0/repositories/ws?pagelen=2&page=ByUK"
        let transport = BitbucketStubTransport(
            responses: [
                .response(
                    Data(
                        """
                        {"pagelen":2,"page":1,"size":3,
                         "values":[{"name":"a"},{"name":"b"}],
                         "next":"\(nextURLString)"}
                        """.utf8
                    ),
                    try makeHTTPResponse(statusCode: 200)
                ),
                .response(
                    Data(
                        """
                        {"pagelen":2,"page":2,"size":3,
                         "values":[{"name":"c"}]}
                        """.utf8
                    ),
                    try makeHTTPResponse(statusCode: 200)
                ),
            ]
        )
        let client = makeClient(transport: transport)

        let first = try await client.send(
            BitbucketRESTRequest<BitbucketPage<TestItem>>.json(
                path: "repositories/ws",
                query: [("pagelen", "2")]
            )
        ).resourcePage
        #expect(first.items.map(\.name) == ["a", "b"])
        #expect(first.nextPageURL?.absoluteString == nextURLString)
        #expect(first.totalCount == 3)

        let second = try await client.send(
            BitbucketRESTRequest<BitbucketPage<TestItem>>.nextPage(
                try #require(first.nextPageURL)
            )
        ).resourcePage
        #expect(second.items.map(\.name) == ["c"])
        #expect(second.nextPageURL == nil)

        let requests = transport.requests
        #expect(requests.count == 2)
        #expect(
            requests[0].url?.absoluteString
                == "https://api.bitbucket.org/2.0/repositories/ws?pagelen=2"
        )
        #expect(requests[1].url?.absoluteString == nextURLString)
        #expect(
            requests[1].value(forHTTPHeaderField: "Authorization")
                == "Bearer bb-secret"
        )
    }

    @Test("A page without size reports no total")
    func pageWithoutSizeHasNoTotal() async throws {
        let client = makeClient(
            .response(
                Data(#"{"pagelen":10,"values":[{"name":"a"}]}"#.utf8),
                try makeHTTPResponse(statusCode: 200)
            )
        )

        let page = try await client.send(
            BitbucketRESTRequest<BitbucketPage<TestItem>>.json(
                path: "x"
            )
        ).resourcePage

        #expect(page.totalCount == nil)
        #expect(page.nextPageURL == nil)
    }

    @Test("Refuses to send the token to an untrusted next URL")
    func rejectsUntrustedNextURL() async throws {
        let untrusted = [
            "https://evil.example.com/2.0/repositories/ws?page=2",
            "http://api.bitbucket.org/2.0/repositories/ws?page=2",
            "https://api.bitbucket.org.evil.example.com/2.0/x",
            "https://api.bitbucket.org:8443/2.0/x",
            "https://api.bitbucket.org/1.0/x",
            "https://user:pw@api.bitbucket.org/2.0/x",
        ]

        for string in untrusted {
            let transport = BitbucketStubTransport(
                .response(Data(), try makeHTTPResponse(statusCode: 200))
            )
            let client = makeClient(transport: transport)

            await #expect(
                throws: BitbucketRESTClientError.untrustedPaginationURL
            ) {
                try await client.send(
                    BitbucketRESTRequest<BitbucketPage<TestItem>>
                        .nextPage(try #require(URL(string: string)))
                )
            }
            #expect(transport.requestCount == 0, "\(string)")
        }
    }

    // MARK: - Errors

    @Test("401 with an empty body maps to unauthenticated")
    func maps401EmptyBody() async throws {
        try await expectError(
            .unauthenticated,
            status: 401,
            body: Data(),
            headers: ["Content-Type": "text/html"]
        )
    }

    @Test("401 with a non-JSON body maps to unauthenticated")
    func maps401TextBody() async throws {
        try await expectError(
            .unauthenticated,
            status: 401,
            body: Data("Unauthorized".utf8),
            headers: ["Content-Type": "text/plain"]
        )
    }

    @Test("401 with a JSON error body maps to unauthenticated")
    func maps401JSONBody() async throws {
        try await expectError(
            .unauthenticated,
            status: 401,
            body: Data(
                #"{"type":"error","error":{"message":"Token is invalid, expired, or not supported for this endpoint."}}"#
                    .utf8
            )
        )
    }

    @Test("403 names the missing scope from error.detail.required")
    func maps403WithRequiredScope() async throws {
        try await expectError(
            .forbidden(missingScopes: ["read:pullrequest:bitbucket"]),
            status: 403,
            body: Data(
                #"{"type":"error","error":{"message":"Your credentials lack one or more required privilege scopes.","detail":{"granted":["read:user:bitbucket"],"required":["read:pullrequest:bitbucket"]}}}"#
                    .utf8
            )
        )
    }

    @Test("403 without a scope detail maps to forbidden with no scopes")
    func maps403WithoutDetail() async throws {
        try await expectError(
            .forbidden(missingScopes: []),
            status: 403,
            body: Data(#"{"type":"error","error":{"message":"No."}}"#.utf8)
        )
        // `detail` can be a plain string, and the body can be text.
        try await expectError(
            .forbidden(missingScopes: []),
            status: 403,
            body: Data(
                #"{"type":"error","error":{"message":"No.","detail":"nope"}}"#
                    .utf8
            )
        )
        try await expectError(
            .forbidden(missingScopes: []),
            status: 403,
            body: Data("Forbidden".utf8)
        )
    }

    @Test("The missing scope reaches the user-facing description")
    func forbiddenDescriptionNamesScope() {
        let error = BitbucketRESTClientError.forbidden(
            missingScopes: ["read:pullrequest:bitbucket"]
        )
        #expect(error.description.contains("read:pullrequest:bitbucket"))
    }

    @Test("404 maps to notFound")
    func maps404() async throws {
        try await expectError(
            .notFound,
            status: 404,
            body: Data(
                #"{"type":"error","error":{"message":"You may not have access to this repository or it no longer exists in this workspace."}}"#
                    .utf8
            )
        )
    }

    @Test("410 maps to gone by status, whatever the message says")
    func maps410ByStatus() async throws {
        try await expectError(
            .gone,
            status: 410,
            body: Data(
                #"{"type":"error","error":{"message":"CHANGE-3071 - Functionality has been deprecated","data":{"announcement_url":"https://example.invalid/announcement"}}}"#
                    .utf8
            )
        )
        // Same status, unrelated body: still gone.
        try await expectError(
            .gone,
            status: 410,
            body: Data("something else entirely".utf8)
        )
    }

    @Test("429 maps to rateLimited and keeps Retry-After")
    func maps429() async throws {
        try await expectError(
            .rateLimited(retryAfterSeconds: 30),
            status: 429,
            body: Data(),
            headers: ["Retry-After": "30"]
        )
        try await expectError(
            .rateLimited(retryAfterSeconds: nil),
            status: 429,
            body: Data()
        )
    }

    @Test("555 (diff timeout) maps to an http error")
    func maps555() async throws {
        try await expectError(
            .http(statusCode: 555),
            status: 555,
            body: Data()
        )
    }

    @Test("Connectivity, cancellation and bad payloads map to client errors")
    func mapsTransportAndDecodingFailures() async throws {
        let offline = makeClient(
            .urlError(URLError(.notConnectedToInternet))
        )
        await #expect(
            throws: BitbucketRESTClientError.connectivity(
                .notConnectedToInternet
            )
        ) {
            try await offline.send(
                BitbucketRESTRequest<TestItem>.json(path: "user")
            )
        }

        let cancelled = makeClient(.cancellation)
        await #expect(throws: BitbucketRESTClientError.cancelled) {
            try await cancelled.send(
                BitbucketRESTRequest<TestItem>.json(path: "user")
            )
        }

        let malformed = makeClient(
            .response(
                Data("not json".utf8),
                try makeHTTPResponse(statusCode: 200)
            )
        )
        await #expect(throws: BitbucketRESTClientError.decoding) {
            try await malformed.send(
                BitbucketRESTRequest<TestItem>.json(path: "user")
            )
        }
    }

    @Test("Client errors map onto the neutral API errors")
    func mapsToNeutralAPIError() {
        #expect(
            GitLabAPIError.bitbucket(.unauthenticated) == .unauthenticated
        )
        #expect(
            GitLabAPIError.bitbucket(.forbidden(missingScopes: ["s"]))
                == .forbidden
        )
        #expect(GitLabAPIError.bitbucket(.notFound) == .notFound)
        #expect(GitLabAPIError.bitbucket(.gone) == .http(statusCode: 410))
        #expect(
            GitLabAPIError.bitbucket(.rateLimited(retryAfterSeconds: 5))
                == .rateLimited(retryAfterSeconds: 5)
        )
        #expect(
            GitLabAPIError.bitbucket(.http(statusCode: 555))
                == .server(statusCode: 555)
        )
        #expect(
            GitLabAPIError.bitbucket(.http(statusCode: 400))
                == .validation(statusCode: 400)
        )
        #expect(
            GitLabAPIError.bitbucket(.untrustedPaginationURL)
                == .invalidRequest(.untrustedPaginationURL)
        )
    }

    // MARK: - Raw bodies

    @Test("Raw responses come back as Data without JSON decoding")
    func returnsRawData() async throws {
        let diff = Data(
            "diff --git a/README.md b/README.md\n--- a/README.md\n+++ b/README.md\n@@ -1 +1 @@\n-old\n+new\n"
                .utf8
        )
        let binary = Data([0xFF, 0xFE, 0x00, 0x7B, 0x80])

        for body in [diff, binary] {
            let transport = BitbucketStubTransport(
                .response(
                    body,
                    try makeHTTPResponse(
                        statusCode: 200,
                        headers: ["Content-Type": "text/plain"]
                    )
                )
            )
            let client = makeClient(transport: transport)

            let data = try await client.send(
                BitbucketRESTRequest<Data>.data(
                    path: "repositories/ws/repo/diff/abc123"
                )
            )

            #expect(data == body)
            let request = try #require(transport.lastRequest)
            #expect(request.value(forHTTPHeaderField: "Accept") == "*/*")
            #expect(
                request.value(forHTTPHeaderField: "Authorization")
                    == "Bearer bb-secret"
            )
        }
    }

    // MARK: - Dates

    @Test("Decodes Bitbucket offset dates, with and without fractions")
    func decodesDates() async throws {
        let utc = try await decodeDate("2026-11-25T13:39:29+00:00")
        #expect(utc.timeIntervalSince1970 == 1_795_613_969)

        let fractional = try await decodeDate(
            "2026-11-25T13:39:29.250000+00:00"
        )
        #expect(
            abs(fractional.timeIntervalSince1970 - 1_795_613_969.25)
                < 0.001
        )

        let offset = try await decodeDate("2026-11-25T15:39:29+02:00")
        #expect(offset == utc)
    }

    @Test("Never prints the token")
    func redactsToken() {
        let authorization = BitbucketAuthorization(token: "bb-secret")
        #expect(!authorization.description.contains("bb-secret"))
        #expect(!authorization.debugDescription.contains("bb-secret"))
    }

    // MARK: - Helpers

    private func expectError(
        _ expected: BitbucketRESTClientError,
        status: Int,
        body: Data,
        headers: [String: String]? = nil
    ) async throws {
        let client = makeClient(
            .response(
                body,
                try makeHTTPResponse(statusCode: status, headers: headers)
            )
        )

        await #expect(throws: expected) {
            try await client.send(
                BitbucketRESTRequest<TestItem>.json(path: "user")
            )
        }
    }

    private func decodeDate(_ value: String) async throws -> Date {
        let client = makeClient(
            .response(
                Data(#"{"created_on":"\#(value)"}"#.utf8),
                try makeHTTPResponse(statusCode: 200)
            )
        )
        return try await client.send(
            BitbucketRESTRequest<TestDate>.json(path: "test")
        ).createdOn
    }

    private func makeClient(
        _ outcome: BitbucketStubTransport.Outcome
    ) -> BitbucketRESTClient<BitbucketStubTransport> {
        makeClient(transport: BitbucketStubTransport(outcome))
    }

    private func makeClient(
        transport: BitbucketStubTransport
    ) -> BitbucketRESTClient<BitbucketStubTransport> {
        BitbucketRESTClient(
            authorization: BitbucketAuthorization(token: "bb-secret"),
            transport: transport
        )
    }

    private func makeHTTPResponse(
        statusCode: Int,
        headers: [String: String]? = nil
    ) throws -> HTTPURLResponse {
        let url = try #require(
            URL(string: "https://api.bitbucket.org/2.0/user")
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

/// Scripted transport: outcomes are consumed in order and the last one
/// repeats. Records every request; never touches the network.
nonisolated final class BitbucketStubTransport:
    GitLabHTTPTransport,
    @unchecked Sendable
{
    enum Outcome: Sendable {
        case response(Data, URLResponse)
        case urlError(URLError)
        case cancellation
    }

    private let lock = NSLock()
    private var outcomes: [Outcome]
    private var recorded: [URLRequest] = []

    init(_ outcome: Outcome) {
        outcomes = [outcome]
    }

    init(responses: [Outcome]) {
        outcomes = responses
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    var requestCount: Int {
        requests.count
    }

    var lastRequest: URLRequest? {
        requests.last
    }

    func data(
        for request: URLRequest
    ) async throws -> (Data, URLResponse) {
        let outcome = nextOutcome(recording: request)

        switch outcome {
        case let .response(data, response):
            return (data, response)
        case let .urlError(error):
            throw error
        case .cancellation:
            throw CancellationError()
        }
    }

    private func nextOutcome(recording request: URLRequest) -> Outcome {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(request)
        return outcomes.count > 1 ? outcomes.removeFirst() : outcomes[0]
    }
}
