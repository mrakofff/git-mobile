import Foundation

nonisolated struct GitLabAPIResponse<Value>: Sendable where Value: Sendable {
    let value: Value
    let metadata: GitLabResponseMetadata
}

typealias GitLabAPIResponseSource = ResponseSource

typealias GitLabAPIResponseEvent = APIResponseEvent

typealias GitLabResponseMetadata = ResponseMetadata

typealias GitLabCacheRefreshBehavior = CacheRefreshBehavior

nonisolated struct GitLabRawAPIResponse: Sendable {
    let body: Data
    let metadata: GitLabResponseMetadata
    let entityTag: String?
    let lastModified: String?
    let isNotModified: Bool

    init(
        body: Data,
        metadata: GitLabResponseMetadata,
        entityTag: String?,
        lastModified: String?,
        isNotModified: Bool = false
    ) {
        self.body = body
        self.metadata = metadata
        self.entityTag = entityTag
        self.lastModified = lastModified
        self.isNotModified = isNotModified
    }
}

nonisolated struct GitLabConditionalRequestValidators:
    Equatable,
    Sendable
{
    let entityTag: String?
    let lastModified: String?

    func apply(to request: inout URLRequest) {
        if let entityTag {
            request.setValue(
                entityTag,
                forHTTPHeaderField: "If-None-Match"
            )
        } else if let lastModified {
            request.setValue(
                lastModified,
                forHTTPHeaderField: "If-Modified-Since"
            )
        }
    }
}
