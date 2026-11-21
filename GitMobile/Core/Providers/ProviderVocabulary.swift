import Foundation

/// Provider-neutral names for the vocabulary shared by the provider
/// seam (see `GitProvider`) — the error, pagination and
/// response-event types that neutral capability protocols use.
///
/// All vocabulary types are now defined in Core:
/// - the error vocabulary in ProviderError.swift and
///   SessionRenewalError.swift (ProviderError, APIError,
///   SessionRenewalError and their payload types);
/// - the response vocabulary in ResourcePages.swift and
///   ResourceResponse.swift.
/// The GitLab provider layer keeps GitLab-prefixed back-aliases
/// pointing down at these Core types; every provider maps its own
/// wire failures into the shared error type (GitHub spike pattern).
