import Foundation

/// Provider-neutral names for the vocabulary shared by the provider
/// seam (see `GitProvider`) — the session error, pagination and
/// response-event types that neutral capability protocols use.
///
/// Step 1 (provider-neutral vocabulary): these are aliases over the
/// existing implementations, which live in `Providers/GitLab/API`
/// and keep their GitLab-named definitions — every provider maps its
/// own wire failures into the shared error type (GitHub spike
/// pattern). Neutralizing the underlying definitions moves to Core
/// step by step; the aliases here give consumers (neutral models,
/// adapters, future providers) names that do not leak provider
/// implementation details.
typealias ProviderError = GitLabSessionClientError

typealias ResourcePage<Item> = GitLabResourcePage<Item>
where Item: Sendable

typealias ResourcePageEvent<Item> =
    GitLabResourcePageEvent<Item>
where Item: Sendable

typealias APIResponseEvent<Value> =
    GitLabAPIResponseEvent<Value>
where Value: Sendable

typealias ResponseSource = GitLabAPIResponseSource

typealias ResponseMetadata = GitLabResponseMetadata

typealias CacheRefreshBehavior =
    GitLabCacheRefreshBehavior
