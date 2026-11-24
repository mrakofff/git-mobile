import Foundation

/// Serves the GitLab-shaped user profile protocol from GitHub REST.
/// The protocol only carries a numeric id, so other users load by id
/// (`GET /user/{account_id}`) rather than by login.
nonisolated struct GitHubUserService<Transport>:
    GitLabUserServing,
    Sendable
where Transport: GitLabHTTPTransport {
    private let client: GitHubRESTClient<Transport>
    private let currentUserID: Int

    init(
        client: GitHubRESTClient<Transport>,
        currentUserID: Int
    ) {
        self.client = client
        self.currentUserID = currentUserID
    }

    @concurrent
    func loadProfile(
        userID: Int,
        refreshBehavior: GitLabCacheRefreshBehavior,
        onResponse:
            @escaping @Sendable (
                GitLabAPIResponseEvent<GitLabUserProfile>
            ) async -> Void
    ) async throws(GitLabSessionClientError) {
        let path = userID == currentUserID
            ? "user"
            : "user/\(userID)"
        let user: GitHubUserProfile
        do {
            user = try await client.send(
                GitHubRESTRequest<GitHubUserProfile>.json(
                    path: path
                )
            )
        } catch {
            throw .github(error)
        }
        await onResponse(
            APIResponseEvent(
                value: GitLabUserProfile(gitHub: user),
                metadata: ResponseMetadata(),
                source: .network
            )
        )
    }

    func loadStatus(
        userID: Int
    ) async throws(GitLabSessionClientError)
        -> GitLabUserStatus
    {
        throw GitHubUnavailableService.notFound()
    }

    func loadGPGKeys(
        userID: Int
    ) async throws(GitLabSessionClientError)
        -> [GitLabUserGPGKey]
    {
        throw GitHubUnavailableService.notFound()
    }

    func setFollowed(
        _ isFollowed: Bool,
        userID: Int
    ) async throws(GitLabSessionClientError) {
        throw GitHubUnavailableService.notFound()
    }
}

nonisolated extension GitLabUserProfile {
    init(gitHub user: GitHubUserProfile) {
        id = user.id
        username = user.login
        name = user.name ?? ""
        state = nil
        isLocked = false
        avatarURL = user.avatarURL
        webURL = user.htmlURL
        createdAt = user.createdAt
        bio = user.bio
        isBot = user.type == "Bot"
        location = user.location
        publicEmail = user.email
        linkedIn = nil
        twitter = user.twitterUsername
        discord = nil
        github = nil
        website = user.blog
        organization = user.company
        jobTitle = nil
        pronouns = nil
        workInformation = nil
        followers = user.followers
        following = user.following
        localTime = nil
        isFollowed = nil
    }
}
