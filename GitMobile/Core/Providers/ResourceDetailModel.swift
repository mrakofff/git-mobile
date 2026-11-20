import Foundation
import Observation

nonisolated enum ResourceDetailState<Resource>:
    Equatable,
    Sendable
where Resource: Equatable & Sendable {
    case idle
    case loading
    case loaded(Resource)
    case failed(ProviderError)
}

@MainActor
@Observable
final class ResourceDetailModel<Resource, Route>
where
    Resource: Equatable & Sendable,
    Route: Sendable
{
    private(set) var state =
        ResourceDetailState<Resource>.idle
    private(set) var refreshError:
        ProviderError?
    private(set) var resourceSource:
        ResponseSource?
    private(set) var cacheStoredAt: Date?

    private let route: Route
    private var hasLoaded = false
    private let loadResource:
        @Sendable (Route) async throws(ProviderError)
            -> Resource
    private let loadResourceEvents:
        (@Sendable (
            Route,
            CacheRefreshBehavior,
            @escaping @Sendable (
                APIResponseEvent<Resource>
            ) async -> Void
        ) async throws(ProviderError) -> Void)?

    init(
        route: Route,
        initialResource: Resource? = nil,
        loadResource: @escaping @Sendable (Route) async throws(
            ProviderError
        ) -> Resource,
        loadResourceEvents:
            (@Sendable (
                Route,
                CacheRefreshBehavior,
                @escaping @Sendable (
                    APIResponseEvent<Resource>
                ) async -> Void
            ) async throws(ProviderError) -> Void)? = nil
    ) {
        self.route = route
        if let initialResource {
            state = .loaded(initialResource)
        }
        self.loadResource = loadResource
        self.loadResourceEvents = loadResourceEvents
    }

    var authenticationFailure: ProviderError? {
        if
            refreshError?
                .requiresReauthentication == true
        {
            return refreshError
        }
        guard
            case let .failed(error) = state,
            error.requiresReauthentication
        else {
            return nil
        }
        return error
    }

    func loadIfNeeded() async {
        guard !hasLoaded else {
            return
        }
        hasLoaded = true
        await load()
    }

    func retry() async {
        hasLoaded = true
        await load()
    }

    @discardableResult
    func reconcileAuthoritative(
        _ resource: Resource
    ) -> Bool {
        guard case .loaded = state else {
            return false
        }

        state = .loaded(resource)
        refreshError = nil
        resourceSource = .network
        cacheStoredAt = nil
        return true
    }

    private func load() async {
        guard state != .loading else {
            return
        }

        let previousState = state
        let previousRefreshError = refreshError
        let previousResourceSource = resourceSource
        let previousCacheStoredAt = cacheStoredAt
        if case .loaded = previousState {
            state = previousState
        } else {
            state = .loading
        }
        refreshError = nil

        do {
            if let loadResourceEvents {
                try await loadResourceEvents(
                    route,
                    previousState == .idle
                        ? .ifStale
                        : .always
                ) { [weak self] event in
                    await self?.apply(event)
                }
            } else {
                let resource = try await loadResource(
                    route
                )
                apply(
                    APIResponseEvent(
                        value: resource,
                        metadata:
                            ResponseMetadata(),
                        source: .network
                    )
                )
            }

            guard !Task.isCancelled else {
                state = previousState
                refreshError =
                    previousRefreshError
                resourceSource =
                    previousResourceSource
                cacheStoredAt =
                    previousCacheStoredAt
                return
            }
        } catch {
            guard
                !Task.isCancelled,
                error != .api(.cancelled)
            else {
                state = previousState
                refreshError =
                    previousRefreshError
                resourceSource =
                    previousResourceSource
                cacheStoredAt =
                    previousCacheStoredAt
                return
            }

            if case .loaded = state {
                refreshError = error
            } else {
                state = .failed(error)
            }
        }
    }

    private func apply(
        _ event: APIResponseEvent<Resource>
    ) {
        state = .loaded(event.value)
        refreshError = nil
        resourceSource = event.source
        cacheStoredAt = event.cacheStoredAt
    }
}
