import Foundation

/// Reactions on issues and issue comments. Reads come from the roll-ups
/// the issue loaders recorded; writes go to the `…/reactions` endpoints.
/// Pull request reviews have no reaction endpoint here and stay
/// unavailable.
nonisolated struct GitHubReactionService<Transport: GitLabHTTPTransport>:
    GitLabEmojiReactionLoading,
    GitLabEmojiReactionMutating,
    Sendable
{
    private let loader: GitHubReactionLoaderAdapter
    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>

    init(
        store: GitHubReactionRollupStore,
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>
    ) {
        loader = GitHubReactionLoaderAdapter(store: store)
        self.client = client
        self.resolver = resolver
    }

    func loadReactionsPage(
        for awardable: GitLabEmojiAwardable,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<GitLabEmojiAward>
    {
        try await loader.loadReactionsPage(
            for: awardable,
            after: nextPageURL
        )
    }

    @concurrent
    func addReaction(
        named name: String,
        to awardable: GitLabEmojiAwardable
    ) async throws(ProviderError)
        -> GitLabEmojiAward
    {
        guard let content = Self.gitHubContent(for: name) else {
            throw GitHubUnavailableService.notFound()
        }
        let path = try await reactionsPath(for: awardable)
        let reaction: GitHubReaction = try await client.sendJSON(
            .post,
            path: path,
            body: GitHubReactionCreateBody(content: content)
        )
        return GitLabEmojiAward(
            id: reaction.id,
            name: GitHubReactionLoaderAdapter.emojiNames[reaction.content]
                ?? reaction.content,
            user: reaction.user.map(GitLabAPIUser.init)
                ?? .gitHubGhost,
            createdAt: reaction.createdAt,
            updatedAt: reaction.createdAt,
            awardableID: 0,
            awardableType: "GitHubReaction"
        )
    }

    @concurrent
    func removeReaction(
        awardID: Int,
        from awardable: GitLabEmojiAwardable
    ) async throws(ProviderError) {
        let path = try await reactionsPath(for: awardable)
        try await client.sendNoContent(
            .delete,
            path: path + "/\(awardID)"
        )
    }

    private static func gitHubContent(for name: String) -> String? {
        GitHubReactionLoaderAdapter.emojiNames
            .first { $0.value == name }?
            .key
    }

    private func reactionsPath(
        for awardable: GitLabEmojiAwardable
    ) async throws(ProviderError) -> String {
        switch awardable {
        case let .resource(.issue(route)):
            let fullPath = try await resolver.resolve(
                repositoryID: route.projectID
            )
            return gitHubRepositoryAPIPath(fullPath)
                + "/issues/\(route.issueIID)/reactions"
        case let .note(id, .issue(route)):
            let fullPath = try await resolver.resolve(
                repositoryID: route.projectID
            )
            return gitHubRepositoryAPIPath(fullPath)
                + "/issues/comments/\(id)/reactions"
        case .resource(.mergeRequest), .note(_, .mergeRequest):
            throw GitHubUnavailableService.notFound()
        }
    }
}
