import Foundation

nonisolated protocol EmojiReactionLoading:
    Sendable
{
    func loadReactionsPage(
        for awardable: GitLabEmojiAwardable,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabEmojiAward
        >

    func loadReactionsFirstPage(
        for awardable: GitLabEmojiAwardable,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabEmojiAward
                >
            ) async -> Void
    ) async throws(ProviderError)
}

extension EmojiReactionLoading {
    func loadReactionsFirstPage(
        for awardable: GitLabEmojiAwardable,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabEmojiAward
                >
            ) async -> Void
    ) async throws(ProviderError) {
        let page = try await loadReactionsPage(
            for: awardable,
            after: nil
        )
        await onPage(
            ResourcePageEvent(
                page: page,
                source: .network
            )
        )
    }
}

nonisolated protocol EmojiReactionMutating:
    Sendable
{
    func addReaction(
        named name: String,
        to awardable: GitLabEmojiAwardable
    ) async throws(ProviderError)
        -> GitLabEmojiAward

    func removeReaction(
        awardID: Int,
        from awardable:
            GitLabEmojiAwardable
    ) async throws(ProviderError)
}

nonisolated struct LiveGitLabEmojiReactionService:
    EmojiReactionLoading,
    EmojiReactionMutating,
    Sendable
{
    private let client:
        any GitLabPaginatedSessionRequestSending

    init(
        client:
            any GitLabPaginatedSessionRequestSending
    ) {
        self.client = client
    }

    @concurrent
    func loadReactionsPage(
        for awardable: GitLabEmojiAwardable,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabEmojiAward
        >
    {
        let request:
            GitLabAPIPageRequest<
                [GitLabEmojiAward]
            > =
                if let nextPageURL {
                    .next(nextPageURL)
                } else {
                    .initial(
                        GitLabEmojiReactionEndpoints
                            .reactions(
                                for: awardable
                            )
                    )
                }
        let response = try await client.sendPage(
            request
        )
        return ResourcePage(
            items: response.value,
            nextPageURL:
                response.metadata.nextPageURL,
            totalCount:
                response.metadata.totalCount
        )
    }

    @concurrent
    func loadReactionsFirstPage(
        for awardable: GitLabEmojiAwardable,
        refreshBehavior:
            CacheRefreshBehavior,
        onPage:
            @escaping @Sendable (
                ResourcePageEvent<
                    GitLabEmojiAward
                >
            ) async -> Void
    ) async throws(ProviderError) {
        try await client.loadPage(
            .initial(
                GitLabEmojiReactionEndpoints
                    .reactions(for: awardable)
            ),
            cachePolicy: .reactions,
            refreshBehavior:
                refreshBehavior
        ) {
            await onPage(
                ResourcePageEvent(
                    apiResponse: $0
                )
            )
        }
    }

    @concurrent
    func addReaction(
        named name: String,
        to awardable: GitLabEmojiAwardable
    ) async throws(ProviderError)
        -> GitLabEmojiAward
    {
        let award = try await client.send(
            GitLabEmojiReactionEndpoints.add(
                name: name,
                to: awardable
            )
        )
        await invalidateReactions(
            for: awardable
        )
        return award
    }

    @concurrent
    func removeReaction(
        awardID: Int,
        from awardable:
            GitLabEmojiAwardable
    ) async throws(ProviderError) {
        let _: GitLabEmptyResponse =
            try await client.send(
                GitLabEmojiReactionEndpoints
                    .remove(
                        awardID: awardID,
                        from: awardable
                    )
            )
        await invalidateReactions(
            for: awardable
        )
    }

    private func invalidateReactions(
        for awardable: GitLabEmojiAwardable
    ) async {
        await client.invalidateCachedResponse(
            GitLabEmojiReactionEndpoints
                .reactions(for: awardable)
        )
    }
}
