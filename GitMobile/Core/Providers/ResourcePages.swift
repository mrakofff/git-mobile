import Foundation

/// One page of a paginated resource list. `nextPageURL` is the
/// opaque continuation URL the provider hands back (GitLab Link
/// headers, GitHub Link headers, Bitbucket cursor URLs); loaders
/// only pass it back to the provider, never inspect it.
nonisolated struct ResourcePage<Item>: Sendable
where Item: Sendable {
    let items: [Item]
    let nextPageURL: URL?
    let totalCount: Int?

    init(
        items: [Item],
        nextPageURL: URL?,
        totalCount: Int? = nil
    ) {
        self.items = items
        self.nextPageURL = nextPageURL
        self.totalCount = totalCount
    }
}

/// A delivered page with the response source and cache stamp —
/// the event the capability protocols' first-page callbacks stream.
nonisolated struct ResourcePageEvent<Item>:
    Sendable
where Item: Sendable {
    let page: ResourcePage<Item>
    let source: ResponseSource
    let cacheStoredAt: Date?

    init(
        page: ResourcePage<Item>,
        source: ResponseSource,
        cacheStoredAt: Date? = nil
    ) {
        self.page = page
        self.source = source
        self.cacheStoredAt = cacheStoredAt
    }

    init(
        apiResponse:
            APIResponseEvent<[Item]>
    ) {
        self.init(
            page: ResourcePage(
                items: apiResponse.value,
                nextPageURL:
                    apiResponse.metadata.nextPageURL,
                totalCount:
                    apiResponse.metadata.totalCount
            ),
            source: apiResponse.source,
            cacheStoredAt:
                apiResponse.cacheStoredAt
        )
    }
}

/// Validates web URLs before they reach UI navigation; URLs through
/// untrusted hops (rendered markdown, provider payloads) must be
/// https, host-ful, and credential-free.
nonisolated enum WebURL {
    static func validated(
        _ url: URL?
    ) -> URL? {
        guard
            let url,
            let components = URLComponents(
                url: url,
                resolvingAgainstBaseURL: false
            ),
            components.scheme?.lowercased() == "https",
            components.host != nil,
            components.user == nil,
            components.password == nil
        else {
            return nil
        }

        return url
    }

    static func projectURL(
        from resourceURL: URL?,
        matchingPathSuffixes:
            [String]
    ) -> URL? {
        guard
            let resourceURL = validated(
                resourceURL
            ),
            var components = URLComponents(
                url: resourceURL,
                resolvingAgainstBaseURL: false
            ),
            let decodedPath =
                components.percentEncodedPath
                    .removingPercentEncoding,
            let suffix =
                matchingPathSuffixes.first(
                    where:
                        decodedPath.hasSuffix
                )
        else {
            return nil
        }

        components.path = String(
            decodedPath.dropLast(
                suffix.count
            )
        )
        components.query = nil
        components.fragment = nil
        return validated(components.url)
    }
}
