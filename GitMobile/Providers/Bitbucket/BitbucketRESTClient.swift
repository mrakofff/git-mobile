import Foundation

nonisolated enum BitbucketAPI {
    /// Bitbucket Cloud serves REST 2.0 from a separate API host.
    static let baseURL = URL(string: "https://api.bitbucket.org/2.0")!
}

/// API-token credential: `Authorization: Bearer <token>`, no email.
nonisolated struct BitbucketAuthorization:
    Sendable,
    Equatable,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    let token: String

    var headerValue: String {
        "Bearer \(token)"
    }

    var description: String {
        "API token (<redacted>)"
    }

    var debugDescription: String {
        description
    }
}

/// One page of a Bitbucket list: `{values, next, pagelen, page, size}`.
/// `next` is an opaque URL (cursors like `page=ByUK` exist), so pages
/// are only ever reached by following it, never constructed.
nonisolated struct BitbucketPage<Item>:
    Decodable,
    Sendable
where Item: Decodable & Sendable {
    let values: [Item]
    let next: URL?
    let pagelen: Int?
    let page: Int?
    let size: Int?

    private enum CodingKeys: String, CodingKey {
        case values
        case next
        case pagelen
        case page
        case size
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        values = try container.decode([Item].self, forKey: .values)
        next = try? container.decodeIfPresent(URL.self, forKey: .next)
        pagelen = try? container.decodeIfPresent(
            Int.self,
            forKey: .pagelen
        )
        // `page` is not always a number; callers must not rely on it.
        page = try? container.decodeIfPresent(Int.self, forKey: .page)
        size = try? container.decodeIfPresent(Int.self, forKey: .size)
    }

    /// `size` is Bitbucket's total across pages and is often absent, so
    /// `totalCount` is nil whenever the envelope omits it.
    var resourcePage: ResourcePage<Item> {
        ResourcePage(items: values, nextPageURL: next, totalCount: size)
    }
}

/// Read-only (GET) request against Bitbucket REST 2.0.
nonisolated struct BitbucketRESTRequest<Response>: Sendable {
    enum Location: Sendable {
        /// Path relative to the API base (`user`, `repositories/ws/repo`).
        /// A trailing slash is kept: `src/main/` is the root listing.
        case path(String, query: [URLQueryItem])
        /// An opaque `next` URL from a previous page, used verbatim.
        case absolute(URL)
    }

    let location: Location
    let accept: String
    let decode: @Sendable (Data) throws -> Response
}

nonisolated extension BitbucketRESTRequest where Response: Decodable & Sendable {
    static func json(
        path: String,
        query: [(key: String, value: String)] = []
    ) -> Self {
        Self(
            location: .path(
                path,
                query: query.map {
                    URLQueryItem(name: $0.key, value: $0.value)
                }
            ),
            accept: "application/json",
            decode: Self.decodeJSON
        )
    }

    /// Follows the `next` URL of a previous page.
    static func nextPage(_ url: URL) -> Self {
        Self(
            location: .absolute(url),
            accept: "application/json",
            decode: Self.decodeJSON
        )
    }

    private static func decodeJSON(_ body: Data) throws -> Response {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .customBitbucketISO8601
        return try decoder.decode(Response.self, from: body)
    }
}

nonisolated extension BitbucketRESTRequest where Response == Data {
    /// Raw bodies (file bytes, `diff` text) — returned as-is, never
    /// JSON-decoded.
    static func data(
        path: String,
        query: [(key: String, value: String)] = []
    ) -> Self {
        Self(
            location: .path(
                path,
                query: query.map {
                    URLQueryItem(name: $0.key, value: $0.value)
                }
            ),
            accept: "*/*"
        ) { $0 }
    }
}

nonisolated struct BitbucketRESTClient<Transport>: Sendable
where Transport: GitLabHTTPTransport {
    private let authorization: BitbucketAuthorization
    private let transport: Transport

    init(
        authorization: BitbucketAuthorization,
        transport: Transport
    ) {
        self.authorization = authorization
        self.transport = transport
    }

    @concurrent
    func send<Response>(
        _ request: BitbucketRESTRequest<Response>
    ) async throws(BitbucketRESTClientError) -> Response {
        guard !Task.isCancelled else {
            throw .cancelled
        }

        let urlRequest = try urlRequest(for: request)

        let data: Data
        let response: URLResponse

        do {
            (data, response) = try await transport.data(for: urlRequest)
        } catch is CancellationError {
            throw .cancelled
        } catch let error as URLError {
            if error.code == .cancelled {
                throw .cancelled
            }
            throw .connectivity(error.code)
        } catch {
            throw .transport
        }

        guard !Task.isCancelled else {
            throw .cancelled
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw .invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw .httpStatus(
                httpResponse.statusCode,
                body: data,
                retryAfterSeconds: Self.retryAfterSeconds(
                    from: httpResponse
                )
            )
        }

        do {
            return try request.decode(data)
        } catch {
            throw .decoding
        }
    }

    func urlRequest<Response>(
        for request: BitbucketRESTRequest<Response>
    ) throws(BitbucketRESTClientError) -> URLRequest {
        let url: URL
        switch request.location {
        case let .path(path, query):
            url = try Self.url(path: path, query: query)
        case let .absolute(nextURL):
            // The token rides on this request: never send it anywhere
            // but the API host.
            guard Self.isTrustedPaginationURL(nextURL) else {
                throw .untrustedPaginationURL
            }
            url = nextURL
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "GET"
        urlRequest.setValue(
            authorization.headerValue,
            forHTTPHeaderField: "Authorization"
        )
        urlRequest.setValue(request.accept, forHTTPHeaderField: "Accept")
        return urlRequest
    }

    private static func url(
        path: String,
        query: [URLQueryItem]
    ) throws(BitbucketRESTClientError) -> URL {
        guard
            var components = URLComponents(
                url: BitbucketAPI.baseURL,
                resolvingAgainstBaseURL: false
            )
        else {
            throw .invalidRequest("malformed base URL")
        }

        var pathComponents = components.path.split(separator: "/")
        pathComponents.append(
            contentsOf: path.split(separator: "/")
        )
        let joined = pathComponents.joined(separator: "/")
        let encoded = joined.addingPercentEncoding(
            withAllowedCharacters: .urlPathAllowed
        ) ?? joined
        components.percentEncodedPath =
            "/" + encoded + (path.hasSuffix("/") ? "/" : "")

        if !query.isEmpty {
            components.queryItems = query
            // `+` would read as a space on the server.
            components.percentEncodedQuery = components
                .percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
        }

        guard let url = components.url else {
            throw .invalidRequest("malformed path or query")
        }
        return url
    }

    private static func isTrustedPaginationURL(_ url: URL) -> Bool {
        guard
            let components = URLComponents(
                url: url,
                resolvingAgainstBaseURL: false
            ),
            let base = URLComponents(
                url: BitbucketAPI.baseURL,
                resolvingAgainstBaseURL: false
            ),
            components.scheme?.lowercased() == "https",
            components.host?.lowercased() == base.host?.lowercased(),
            (components.port ?? 443) == 443,
            components.user == nil,
            components.password == nil,
            components.fragment == nil
        else {
            return false
        }

        return components.path == base.path
            || components.path.hasPrefix(base.path + "/")
    }

    private static func retryAfterSeconds(
        from response: HTTPURLResponse
    ) -> Int? {
        guard
            let value = response
                .value(forHTTPHeaderField: "Retry-After")?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            let seconds = Int(value),
            seconds >= 0
        else {
            return nil
        }

        return seconds
    }
}

extension JSONDecoder.DateDecodingStrategy {
    /// Bitbucket dates carry an explicit offset
    /// (`2026-11-25T13:39:29+00:00`), with optional fractional seconds.
    nonisolated static let customBitbucketISO8601 =
        JSONDecoder.DateDecodingStrategy.custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [
                .withInternetDateTime,
                .withFractionalSeconds,
            ]

            if let date = formatter.date(from: string) {
                return date
            }

            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: string) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid Bitbucket date: \(string)"
            )
        }
}
