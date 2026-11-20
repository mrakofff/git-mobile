import Foundation

/// Provider-neutral names for the vocabulary shared by the provider
/// seam (see `GitProvider`) — the session error, pagination and
/// response-event types that neutral capability protocols use.
///
/// The response vocabulary (ResourcePage/ResourcePageEvent/
/// APIResponseEvent/ResponseSource/ResponseMetadata/
/// CacheRefreshBehavior) is defined in Core (ResourcePages.swift,
/// ResourceResponse.swift); the aliases below only cover the error
/// type, whose underlying definition still lives in the GitLab
/// provider layer — every provider maps its own wire failures into
/// the shared error type (GitHub spike pattern).
typealias ProviderError = GitLabSessionClientError
