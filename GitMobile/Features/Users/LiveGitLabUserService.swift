import Foundation

nonisolated protocol UserServing: Sendable {
    func loadProfile(
        userID: Int,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabUserProfile>
            ) async -> Void
    ) async throws(ProviderError)

    func loadStatus(
        userID: Int
    ) async throws(ProviderError)
        -> GitLabUserStatus

    func loadGPGKeys(
        userID: Int
    ) async throws(ProviderError)
        -> [GitLabUserGPGKey]

    func setFollowed(
        _ isFollowed: Bool,
        userID: Int
    ) async throws(ProviderError)
}

nonisolated struct LiveGitLabUserService:
    UserServing,
    Sendable
{
    private let client:
        any GitLabSessionRequestSending

    init(
        client: any GitLabSessionRequestSending
    ) {
        self.client = client
    }

    @concurrent
    func loadProfile(
        userID: Int,
        refreshBehavior: CacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                APIResponseEvent<GitLabUserProfile>
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadResponse(
            GitLabUserEndpoints.profile(
                userID: userID
            ),
            cachePolicy: .userProfile,
            refreshBehavior: refreshBehavior,
            onResponse: onResponse
        )
    }

    @concurrent
    func loadStatus(
        userID: Int
    ) async throws(ProviderError)
        -> GitLabUserStatus
    {
        try await client.send(
            GitLabUserEndpoints.status(
                userID: userID
            )
        )
    }

    @concurrent
    func loadGPGKeys(
        userID: Int
    ) async throws(ProviderError)
        -> [GitLabUserGPGKey]
    {
        try await client.send(
            GitLabUserEndpoints.gpgKeys(
                userID: userID
            )
        )
    }

    @concurrent
    func setFollowed(
        _ isFollowed: Bool,
        userID: Int
    ) async throws(ProviderError) {
        let endpoint = isFollowed
            ? GitLabUserEndpoints.follow(
                userID: userID
            )
            : GitLabUserEndpoints.unfollow(
                userID: userID
            )

        do {
            let _: GitLabEmptyResponse =
                try await client.send(endpoint)
            await client.invalidateCachedResponse(
                GitLabUserEndpoints.profile(
                    userID: userID
                )
            )
        } catch {
            if
                error.mutationDeliveryCertainty
                    == .deliveryUnknown
            {
                await client.invalidateCachedResponse(
                    GitLabUserEndpoints.profile(
                        userID: userID
                    )
                )
            }
            throw error
        }
    }
}
