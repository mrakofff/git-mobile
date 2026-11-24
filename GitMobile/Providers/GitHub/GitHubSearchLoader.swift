import Foundation

// Global search on GitHub (G5). The shared search UI speaks the
// GitLab-shaped `GitLabSearchResult`; GitHub's `/search/*`
// endpoints map onto them per scope. The search API rate limit
// (30 requests per minute) is absorbed by the shared debounce in
// `GitLabGlobalSearchModel`; a 403/429 with
// `X-RateLimit-Remaining: 0` surfaces as the rate-limit error the
// client already maps.

/// `/search/*` envelope: items plus the total count the result
/// header shows.
nonisolated struct GitHubSearchEnvelope<Item:
    Decodable & Sendable
>:
    Decodable,
    Sendable
{
    let totalCount: Int
    let items: [Item]

    private enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case items
    }
}


nonisolated extension GitLabProjectSearchResult {
    /// GitLab-named search result from a GitHub repository payload
    /// (`/search/repositories`).
    init(repository: GitHubRepository) {
        self.init(
            id: repository.id,
            name: repository.name,
            nameWithNamespace: repository.fullName,
            pathWithNamespace: repository.fullName,
            description: repository.projectDescription,
            webURL: repository.htmlURL,
            avatarURL: repository.owner.avatarURL,
            visibility: repository.isPrivate
                ? .privateAccess : .publicAccess,
            starCount: repository.starCount,
            lastActivityAt: repository.updatedAt
        )
    }
}

extension GitHubRESTClient {
    /// One `/search/*` round trip through the raw client, so the
    /// Link header's `next` page keeps loading beyond the first
    /// page of results; the body decodes into the typed envelope.
    @concurrent
    func sendSearch<Item: Decodable & Sendable>(
        envelope: GitHubSearchEnvelope<Item>.Type,
        path: String,
        query: [(key: String, value: String)]
    ) async throws(GitLabSessionClientError)
        -> (
            page: GitHubSearchEnvelope<Item>,
            nextPageURL: URL?
        )
    {
        let response: GitHubRawRESTResponse
        do {
            response = try await sendRaw(
                GitHubRESTRequest<GitHubSearchEnvelope<Item>>
                    .json(
                        path: path,
                        query: query
                    )
            )
        } catch {
            throw .github(error)
        }
        do {
            return try (
                JSONDecoder
                    .withGitHubDates()
                    .decode(
                        GitHubSearchEnvelope<Item>.self,
                        from: response.body
                    ),
                response.nextPageURL
            )
        } catch {
            throw .api(.decoding)
        }
    }
}

nonisolated struct GitHubSearchLoader<
    Transport: GitLabHTTPTransport
>:
    GitLabSearchLoading,
    Sendable
{
    static var pageSize: Int { 20 }

    private let client: GitHubRESTClient<Transport>
    private let resolver:
        GitHubRepositoryPathResolver<Transport>

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>
    ) {
        self.client = client
        self.resolver = resolver
    }

    @concurrent
    func loadPage(
        scope: GitLabSearchScope,
        query: String,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabSearchPage
    {
        let relativePath =
            try GitHubPagination.validatedRelativePath(
                nextPageURL,
                apiBaseURL: client.apiBaseURL
            )

        let requestPath: String
        var pageQuery: [(key: String, value: String)] = []
        if let relativePath {
            requestPath = relativePath
        } else {
            requestPath = Self.searchPath(for: scope)
            pageQuery = [
                (
                    "q",
                    Self.searchQuery(
                        for: scope,
                        query: query
                    )
                ),
                ("per_page", String(Self.pageSize)),
            ]
        }

        switch scope {
        case .projects:
            let search = try await client.sendSearch(
                envelope: GitHubSearchEnvelope<GitHubRepository>
                    .self,
                path: requestPath,
                query: pageQuery
            )
            return Self.page(
                search.page.items.map {
                    GitLabSearchResult.project(
                        GitLabProjectSearchResult(
                            repository: $0
                        )
                    )
                },
                nextPageURL: search.nextPageURL,
                totalCount: search.page.totalCount
            )
        case .issues:
            return try await loadWorkItems(
                path: requestPath,
                query: pageQuery,
                keep: { !$0.isPullRequest }
            )
        case .mergeRequests:
            return try await loadWorkItems(
                path: requestPath,
                query: pageQuery,
                keep: { $0.isPullRequest }
            )
        case .users:
            let search = try await client.sendSearch(
                envelope: GitHubSearchEnvelope<GitHubUserSummary>
                    .self,
                path: requestPath,
                query: pageQuery
            )
            return Self.page(
                search.page.items.map { user in
                    GitLabSearchResult.user(
                        GitLabAPIUser(
                            id: user.id,
                            username: user.login,
                            name: user.displayName,
                            avatarURL: user.avatarURL,
                            webURL: nil
                        )
                    )
                },
                nextPageURL: search.nextPageURL,
                totalCount: search.page.totalCount
            )
        }
    }

    // MARK: Search items -> search results

    @concurrent
    private func loadWorkItems(
        path: String,
        query: [(key: String, value: String)],
        keep: @escaping @Sendable (GitHubIssue) -> Bool
    ) async throws(GitLabSessionClientError)
        -> GitLabSearchPage
    {
        let search = try await client.sendSearch(
            envelope: GitHubSearchEnvelope<GitHubIssue>.self,
            path: path,
            query: query
        )
        let page = search.page

        let results = page.items.filter(keep).map {
            issue -> GitLabSearchResult in
            let repositoryPath = issue.repositoryPath ?? ""
            let repositoryID = gitHubSearchRepositoryID(
                path: repositoryPath
            )
            resolver.remember(
                repositoryID: repositoryID,
                fullPath: repositoryPath
            )
            // GitLab says `opened`; issue/merge request rows and
            // routes read states off that wording.
            let state = issue.state == "open"
                ? "opened" : issue.state
            let user = issue.user.map(GitLabAPIUser.init)
                ?? .gitHubGhost
            if issue.isPullRequest {
                return GitLabSearchResult.mergeRequest(
                    GitLabMergeRequestSearchResult(
                        id: issue.id,
                        iid: issue.number,
                        projectID: repositoryID,
                        title: issue.title,
                        description: GitHubMarkdownBody
                            .normalized(issue.body),
                        state: state,
                        draft: nil,
                        legacyWorkInProgress: nil,
                        labels: issue.labels
                            .map(\.name),
                        author: user,
                        updatedAt: issue.updatedAt,
                        webURL: issue.htmlURL
                    )
                )
            }
            return GitLabSearchResult.issue(
                GitLabIssueSearchResult(
                    issue: GitLabIssue(
                        issue,
                        projectID: repositoryID,
                        repositoryPath: repositoryPath
                    )
                )
            )
        }
        return Self.page(
            results,
            nextPageURL: search.nextPageURL,
            totalCount: page.totalCount
        )
    }

    // MARK: Mapping

    private static func page(
        _ results: [GitLabSearchResult],
        nextPageURL: URL?,
        totalCount: Int?
    ) -> GitLabSearchPage {
        GitLabSearchPage(
            results: results,
            nextPageURL: nextPageURL,
            totalCount: totalCount
        )
    }

    /// `/search/repositories`, `/search/issues` and
    /// `/search/users`; issues and pull requests share
    /// `/search/issues` and split by the `type:` qualifier.
    private static func searchPath(
        for scope: GitLabSearchScope
    ) -> String {
        switch scope {
        case .projects:
            "search/repositories"
        case .issues, .mergeRequests:
            "search/issues"
        case .users:
            "search/users"
        }
    }

    private static func searchQuery(
        for scope: GitLabSearchScope,
        query: String
    ) -> String {
        switch scope {
        case .issues:
            "\(query) type:issue"
        case .mergeRequests:
            "\(query) type:pr"
        case .projects, .users:
            query
        }
    }
}
