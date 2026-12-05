import Foundation

nonisolated enum GitHubRESTClientError:
    Error,
    Equatable,
    Sendable,
    LocalizedError,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case invalidRequest(String)
    case unauthenticated
    case forbidden
    case notFound
    case http(statusCode: Int)
    case rateLimited(retryAfterSeconds: Int?)
    case connectivity(URLError.Code)
    case cancelled
    case invalidResponse
    case decoding
    case transport

    var description: String {
        switch self {
        case let .invalidRequest(detail):
            "The GitHub request could not be constructed: \(detail)."
        case .unauthenticated:
            "Your GitHub credential is no longer valid. Sign in again."
        case .forbidden:
            "Your GitHub account does not have permission to do that."
        case .notFound:
            "GitHub could not find that resource, or you cannot access it."
        case let .http(statusCode):
            "GitHub returned an unexpected response (HTTP \(statusCode))."
        case let .rateLimited(retryAfterSeconds):
            if let retryAfterSeconds {
                "GitHub is receiving too many requests. Try again in \(retryAfterSeconds) seconds."
            } else {
                "GitHub is receiving too many requests. Try again later."
            }
        case let .connectivity(code):
            Self.connectivityDescription(for: code)
        case .cancelled:
            "The GitHub request was cancelled."
        case .invalidResponse:
            "GitHub returned an invalid network response."
        case .decoding:
            "GitHub returned data that this version of \(AppBranding.appName) could not read."
        case .transport:
            "The GitHub request could not be completed."
        }
    }

    var debugDescription: String {
        description
    }

    var errorDescription: String? {
        description
    }

    private static func connectivityDescription(
        for code: URLError.Code
    ) -> String {
        switch code {
        case .notConnectedToInternet:
            "Connect to the internet and try again."
        case .timedOut:
            "The GitHub request timed out."
        case .cannotFindHost:
            "The GitHub host could not be found."
        case .cannotConnectToHost:
            "Git Mobile could not connect to the GitHub host."
        case .networkConnectionLost:
            "The network connection was lost."
        case .secureConnectionFailed,
             .serverCertificateHasBadDate,
             .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid:
            "Git Mobile could not establish a secure connection to GitHub."
        default:
            "A network error prevented the GitHub request."
        }
    }

    static func httpStatus(
        _ statusCode: Int,
        retryAfterSeconds: Int? = nil
    ) -> Self {
        switch statusCode {
        case 401:
            .unauthenticated
        case 403:
            // 403 can be rate limiting or permission; rate limit reports
            // x-ratelimit-remaining: 0, which the caller inspects.
            .forbidden
        case 404:
            .notFound
        case 429:
            .rateLimited(
                retryAfterSeconds: retryAfterSeconds
            )
        case 500...599:
            .http(statusCode: statusCode)
        default:
            .http(statusCode: statusCode)
        }
    }

    static func mapping(_ error: GitLabAPIError) -> Self {
        switch error {
        case .invalidRequest:
            .invalidRequest("unmappable request construction failure")
        case .unauthenticated:
            .unauthenticated
        case .forbidden:
            .forbidden
        case .notFound:
            .notFound
        case let .validation(statusCode):
            .http(statusCode: statusCode)
        case let .rateLimited(retryAfterSeconds):
            .rateLimited(retryAfterSeconds: retryAfterSeconds)
        case let .server(statusCode):
            .http(statusCode: statusCode)
        case let .http(statusCode):
            .http(statusCode: statusCode)
        case let .connectivity(code):
            .connectivity(code)
        case .cancelled:
            .cancelled
        case .invalidResponse:
            .invalidResponse
        case .decoding:
            .decoding
        case .transport:
            .transport
        }
    }
}

/// The conditional-request validators a cached GET response left
/// behind. GitHub's REST API vouches for conditional requests only
/// via the entity tag, so a cache entry without one never revalidates.
nonisolated struct GitHubConditionalRequestValidators:
    Equatable,
    Sendable
{
    let entityTag: String

    func apply(to request: inout URLRequest) {
        request.setValue(
            entityTag,
            forHTTPHeaderField: "If-None-Match"
        )
    }
}

/// Bounded (64-entry) cache of the last entity tag and body per
/// conditional GET key. The key is the request URL, so entries of
/// two accounts on different hosts (or the same user on two hosts)
/// never mix. In-memory only: entries live as long as the process,
/// across client instances.
nonisolated final class GitHubRESTResponseCache: Sendable {
    static let shared = GitHubRESTResponseCache()

    struct Entry: Sendable {
        let entityTag: String
        let body: Data
    }

    private let limit = 64
    private let lock = NSLock()
    private nonisolated(unsafe) var entries: [String: Entry] = [:]
    // Keys from least to most recently used.
    private nonisolated(unsafe) var recency: [String] = []

    func entry(
        matching key: String
    ) -> Entry? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[key] else {
            return nil
        }
        touch(key)
        return entry
    }

    func store(
        _ entry: Entry,
        for key: String
    ) {
        lock.lock()
        defer { lock.unlock() }
        entries[key] = entry
        touch(key)
        while recency.count > limit {
            entries.removeValue(forKey: recency.removeFirst())
        }
    }

    func removeEntry(
        matching key: String
    ) {
        lock.lock()
        defer { lock.unlock() }
        entries.removeValue(forKey: key)
        recency.removeAll { $0 == key }
    }

    private func touch(_ key: String) {
        recency.removeAll { $0 == key }
        recency.append(key)
    }
}

/// Raw GitHub REST response: body plus the response metadata the
/// callers need (Link-header pagination, status information).
nonisolated struct GitHubRawRESTResponse: Equatable, Sendable {
    let body: Data
    let statusCode: Int
    let nextPageURL: URL?
    /// Page number of the last page from the Link header's
    /// `rel="last"` (×1000 for a 100-per-page response), when the
    /// response paginates.
    let lastPageNumber: Int?
    let rateLimitRemaining: Int?

    init(
        body: Data,
        statusCode: Int,
        nextPageURL: URL?,
        lastPageNumber: Int? = nil,
        rateLimitRemaining: Int?
    ) {
        self.body = body
        self.statusCode = statusCode
        self.nextPageURL = nextPageURL
        self.lastPageNumber = lastPageNumber
        self.rateLimitRemaining = rateLimitRemaining
    }
}

/// Keeps the freshest authorization between requests: after a
/// reactive refresh the rotated token must not fall back to the
/// stale one, or every later request would pay the 401→refresh→retry
/// toll again and rotate the refresh token needlessly.
nonisolated final class GitHubAuthorizationBox: Sendable {
    private let lock = NSLock()
    // Written under the lock only; reads race nothing else of note.
    private nonisolated(unsafe) var authorization: GitHubAuthorization

    init(authorization: GitHubAuthorization) {
        self.authorization = authorization
    }

    func get() -> GitHubAuthorization {
        lock.lock()
        defer { lock.unlock() }
        return authorization
    }

    func set(_ authorization: GitHubAuthorization) {
        lock.lock()
        defer { lock.unlock() }
        self.authorization = authorization
    }
}

nonisolated struct GitHubRESTClient<Transport>: Sendable
where Transport: GitLabHTTPTransport {
    private let host: GitHubHost
    private let authorizationBox: GitHubAuthorizationBox
    private let transport: Transport
    private let sleep:
        @Sendable (Duration) async throws -> Void
    /// SPIKE reactive OAuth refresh: called when a signed request
    /// answers 401. Returns the rotated authorization, or nil when
    /// the session cannot refresh — the 401 then surfaces unchanged.
    private let refreshAuthorization:
        @Sendable () async -> GitHubAuthorization?
    /// Entity-tag cache for conditional GETs; nil disables it.
    private let responseCache: GitHubRESTResponseCache?

    var apiBaseURL: URL {
        host.apiBaseURL
    }

    /// The authorization requests currently go out with, including a
    /// refreshed token after a reactive OAuth refresh.
    func currentAuthorization() -> GitHubAuthorization {
        authorizationBox.get()
    }

    init(
        host: GitHubHost,
        authorization: GitHubAuthorization,
        transport: Transport,
        sleep:
            @escaping @Sendable (Duration) async throws -> Void = {
                duration in
                try await Task.sleep(for: duration)
            },
        refreshAuthorization:
            @escaping @Sendable () async -> GitHubAuthorization? = { nil },
        responseCache:
            GitHubRESTResponseCache? = .shared
    ) {
        self.host = host
        self.authorizationBox = GitHubAuthorizationBox(
            authorization: authorization
        )
        self.transport = transport
        self.sleep = sleep
        self.refreshAuthorization = refreshAuthorization
        self.responseCache = responseCache
    }

    @concurrent
    func send<Response>(
        _ request: GitHubRESTRequest<Response>
    ) async throws(GitHubRESTClientError) -> Response {
        let raw = try await sendRaw(request)
        do {
            return try request.decode(raw.body)
        } catch {
            throw .decoding
        }
    }

    /// Sends a request and returns the raw response, surfacing the
    /// Link-header `next` for pagination callers.
    @concurrent
    func sendRaw<Response>(
        _ request: GitHubRESTRequest<Response>
    ) async throws(GitHubRESTClientError) -> GitHubRawRESTResponse {
        try await sendRaw(
            request,
            authorization: authorizationBox.get()
        )
    }

    private func sendRaw<Response>(
        _ request: GitHubRESTRequest<Response>,
        authorization: GitHubAuthorization,
        mayRefresh: Bool = true
    ) async throws(GitHubRESTClientError) -> GitHubRawRESTResponse {
        guard !Task.isCancelled else {
            throw .cancelled
        }

        var urlRequest = try urlRequest(
            for: request,
            authorization: authorization
        )

        // Conditional GET: revalidate a cached body with If-None-Match
        // instead of paying the full payload (and rate-limit quota).
        // Only the first attempt carries the validator; the 401 retry
        // below goes out unconditional. The key covers the URL as
        // sent — including an embedded `path?query` pagination link.
        let cacheKey = Self.cacheKey(
            for: urlRequest,
            acceptHeader: request.acceptHeader
        )
        var validators: GitHubConditionalRequestValidators?
        if
            mayRefresh,
            request.method == .get,
            let entry = responseCache?.entry(matching: cacheKey)
        {
            let conditionalValidators = GitHubConditionalRequestValidators(
                entityTag: entry.entityTag
            )
            conditionalValidators.apply(to: &urlRequest)
            validators = conditionalValidators
        }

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
        guard
            let httpResponse = response as? HTTPURLResponse
        else {
            throw .invalidResponse
        }

        // 304: the cached body is still current — serve it and
        // refresh the stored entry. Without a cached body a 304
        // cannot be honoured; treat it as an invalid response.
        if httpResponse.statusCode == 304 {
            guard
                let validators,
                let entry = responseCache?.entry(
                    matching: cacheKey
                )
            else {
                throw .invalidResponse
            }

            // GitHub may re-issue the tag on 304; keep the freshest.
            let refreshedEntry = GitHubRESTResponseCache.Entry(
                entityTag: Self.entityTag(
                    from: httpResponse
                ) ?? entry.entityTag,
                body: entry.body
            )
            responseCache?.store(
                refreshedEntry,
                for: cacheKey
            )

            return GitHubRawRESTResponse(
                body: refreshedEntry.body,
                statusCode: httpResponse.statusCode,
                // No Link header on 304: callers must not read
                // pagination metadata off a not-modified response.
                nextPageURL: nil,
                lastPageNumber: nil,
                rateLimitRemaining: Self.rateLimitRemaining(
                    from: httpResponse
                )
            )
        }

        guard
            (200..<300).contains(httpResponse.statusCode)
        else {
            // An expired user access token answers 401 on reads: one
            // reactive refresh, then a single retry with the rotated
            // token (writes are not replayed).
            if
                mayRefresh,
                httpResponse.statusCode == 401,
                request.method == .get,
                let refreshed = await refreshAuthorization()
            {
                await authorizationBox.set(refreshed)
                return try await sendRaw(
                    request,
                    authorization: refreshed,
                    mayRefresh: false
                )
            }

            // 401/403 mean the credential or scope is wrong — the
            // stale cache entry must not linger either.
            if
                httpResponse.statusCode == 401
                    || httpResponse.statusCode == 403
            {
                responseCache?.removeEntry(
                    matching: cacheKey
                )
            }

            throw Self.error(
                for: httpResponse
            )
        }

        // A fresh 2xx with an entity tag refreshes the cached body.
        if
            request.method == .get,
            let entityTag = Self.entityTag(
                from: httpResponse
            )
        {
            responseCache?.store(
                GitHubRESTResponseCache.Entry(
                    entityTag: entityTag,
                    body: data
                ),
                for: cacheKey
            )
        }

        return GitHubRawRESTResponse(
            body: data,
            statusCode: httpResponse.statusCode,
            nextPageURL: Self.nextPageURL(
                from: httpResponse
            ),
            lastPageNumber: Self.lastPageNumber(
                from: httpResponse
            ),
            rateLimitRemaining: Self.rateLimitRemaining(
                from: httpResponse
            )
        )
    }

    /// Cache key of a conditional GET: the URL as sent (its host
    /// gives per-account isolation; pagination links land here
    /// verbatim) plus the media type the response was rendered with.
    private static func cacheKey(
        for urlRequest: URLRequest,
        acceptHeader: String?
    ) -> String {
        guard urlRequest.httpMethod == "GET" else {
            // Writes never revalidate; the key can never match.
            return ""
        }
        return (urlRequest.url?.absoluteString ?? "")
            + "|"
            + (acceptHeader ?? "application/vnd.github+json")
    }

    private static func entityTag(
        from response: HTTPURLResponse
    ) -> String? {
        guard
            let value = response
                .value(forHTTPHeaderField: "ETag")?
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                ),
            !value.isEmpty
        else {
            return nil
        }
        return value
    }

    func urlRequest<Response>(
        for request: GitHubRESTRequest<Response>
    ) throws(GitHubRESTClientError) -> URLRequest {
        try urlRequest(for: request, authorization: authorizationBox.get())
    }

    private func urlRequest<Response>(
        for request: GitHubRESTRequest<Response>,
        authorization: GitHubAuthorization
    ) throws(GitHubRESTClientError) -> URLRequest {
        var components = URLComponents(
            url: host.apiBaseURL,
            resolvingAgainstBaseURL: false
        )!

        // Pagination hands back `path?query` relative links; the query
        // must not pass through path encoding (`?` would become %3F).
        let pathAndQuery = request.path.split(
            separator: "?",
            maxSplits: 1,
            omittingEmptySubsequences: false
        )
        let requestPath = pathAndQuery.first.map(String.init) ?? ""
        let embeddedQuery =
            pathAndQuery.count > 1 ? String(pathAndQuery[1]) : nil

        var pathComponents = components.path.split(
            separator: "/"
        )
        pathComponents.append(
            contentsOf: requestPath.split(
                separator: "/"
            )
        )
        // URLComponents requires a leading slash for a valid URL.
        let path = pathComponents.joined(separator: "/")
        components.percentEncodedPath =
            "/" + (path.addingPercentEncoding(
                withAllowedCharacters: .urlPathAllowed
            ) ?? path)

        if let embeddedQuery, !embeddedQuery.isEmpty {
            components.percentEncodedQuery = embeddedQuery
        } else if !request.query.isEmpty {
            components.queryItems = request.query.map {
                URLQueryItem(
                    name: $0.key,
                    value: $0.value
                )
            }
        }

        guard let url = components.url else {
            throw .invalidRequest("malformed path or query")
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.setValue(
            authorization.headerValue,
            forHTTPHeaderField: "Authorization"
        )
        urlRequest.setValue(
            request.acceptHeader,
            forHTTPHeaderField: "Accept"
        )
        urlRequest.setValue(
            "2022-11-28",
            forHTTPHeaderField: "X-GitHub-Api-Version"
        )
        if let body = request.body {
            urlRequest.httpBody = body
            urlRequest.setValue(
                "application/vnd.github+json",
                forHTTPHeaderField: "Content-Type"
            )
        }
        return urlRequest
    }

    private static func error(
        for response: HTTPURLResponse
    ) -> GitHubRESTClientError {
        if
            response.statusCode == 403,
            rateLimitRemaining(from: response) == 0
        {
            return .rateLimited(
                retryAfterSeconds: retryAfterSeconds(
                    from: response
                )
            )
        }

        return .httpStatus(
            response.statusCode,
            retryAfterSeconds: retryAfterSeconds(
                from: response
            )
        )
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

    private static func rateLimitRemaining(
        from response: HTTPURLResponse
    ) -> Int? {
        guard
            let value = response
                .value(
                    forHTTPHeaderField: "X-RateLimit-Remaining"
                )?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        else {
            return nil
        }

        return Int(value)
    }

    private static func nextPageURL(
        from response: HTTPURLResponse
    ) -> URL? {
        guard
            let link = response
                .value(forHTTPHeaderField: "Link")
        else {
            return nil
        }

        return parseLinkHeader(link)
    }

    /// Parses `Link: <url>; rel="next", <url>; rel="prev", …`.
    private static func parseLinkHeader(
        _ header: String
    ) -> URL? {
        var nextURL: URL?

        for segment in header.split(separator: ",") {
            let fields = segment.split(separator: ";")
            guard
                !fields.isEmpty
            else {
                continue
            }

            let target = fields[0]
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .trimmingStandardAngleBrackets()

            guard !target.isEmpty else {
                continue
            }

            let hasRelNext = fields.dropFirst().contains {
                (field: Substring) in
                let fieldText = field
                    .trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
                guard fieldText.hasPrefix("rel=") else {
                    return false
                }
                let value = fieldText.dropFirst(4)
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                return value == "next"
            }

            guard hasRelNext else {
                continue
            }

            if let url = URL(string: target) {
                nextURL = url
            }
        }

        return nextURL
    }

    /// Page number of the Link header's `rel="last"` target, when
    /// present (`page=N` in its query). GitHub paginates list
    /// endpoints without a total header, so `last` is the count
    /// source for per-page-sized listings.
    static func lastPageNumber(
        from response: HTTPURLResponse
    ) -> Int? {
        guard
            let link = response
                .value(forHTTPHeaderField: "Link")
        else {
            return nil
        }

        for segment in link.split(separator: ",") {
            let fields = segment.split(separator: ";")
            guard
                !fields.isEmpty
            else {
                continue
            }

            let target = fields[0]
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .trimmingStandardAngleBrackets()

            let hasRelLast = fields.dropFirst().contains {
                (field: Substring) in
                let fieldText = field
                    .trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
                guard fieldText.hasPrefix("rel=") else {
                    return false
                }
                let value = fieldText.dropFirst(4)
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                return value == "last"
            }

            guard hasRelLast else {
                continue
            }

            guard
                let url = URL(string: target),
                let components = URLComponents(
                    url: url,
                    resolvingAgainstBaseURL: false
                ),
                let pageText = components
                    .queryItems?
                    .first(where: { $0.name == "page" })?
                    .value,
                let page = Int(pageText),
                page > 0
            else {
                return nil
            }
            return page
        }

        return nil
    }
}

private extension String {
    nonisolated func trimmingStandardAngleBrackets() -> String {
        trimmingCharacters(
            in: CharacterSet(charactersIn: "<>\" ")
        )
    }
}

nonisolated struct GitHubRESTRequest<Response>: Sendable {
    enum `Method`: String, Sendable {
        case get = "GET"
        /// Bodyless action endpoints (rerun, cancel).
        case post = "POST"
        /// Notifications: mark a thread or everything read.
        case patch = "PATCH"
        case put = "PUT"
        /// Removals, e.g. unstarring a repository.
        case delete = "DELETE"
    }

    let method: `Method`
    /// REST v3 path relative to the API root (leading slash optional),
    /// e.g. `user/repos` or `repos/octocat/hello-world/contents/README.md`.
    let path: String
    let query: [(key: String, value: String)]
    /// Optional media-type override (e.g. `application/vnd.github.raw`).
    let acceptHeader: String?
    /// Optional JSON request body; sent with `application/vnd.github+json`.
    let body: Data?
    let decode: @Sendable (Data) throws -> Response

    init(
        method: `Method` = .get,
        path: String,
        query: [(key: String, value: String)] = [],
        acceptHeader: String? = nil,
        body: Data? = nil,
        decode: @escaping @Sendable (Data) throws -> Response
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.acceptHeader = acceptHeader
        self.body = body
        self.decode = decode
    }
}

extension GitHubRESTRequest where Response: Decodable & Sendable {
    static func json(
        path: String,
        query: [(key: String, value: String)] = []
    ) -> Self {
        Self(
            path: path,
            query: query,
            acceptHeader: "application/vnd.github+json"
        ) { body in
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .customGitHubISO8601
            return try decoder.decode(
                Response.self,
                from: body
            )
        }
    }
}

extension GitHubRESTRequest where Response == Void {
    /// Action endpoint whose response body the app has no use for:
    /// only the status code matters.
    static func action(
        method: `Method` = .post,
        path: String,
        body: Data? = nil
    ) -> Self {
        Self(
            method: method,
            path: path,
            acceptHeader: "application/vnd.github+json",
            body: body
        ) { _ in }
    }
}

extension JSONDecoder.DateDecodingStrategy {
    nonisolated static let customGitHubISO8601 =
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
                debugDescription: "Invalid GitHub date: \(string)"
            )
        }
}
