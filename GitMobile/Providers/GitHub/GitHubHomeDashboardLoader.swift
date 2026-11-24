import Foundation

// Home dashboard on GitHub (G5): "Your Issues" and "Your Merge
// Requests" come from the search API (`assignee:@me`,
// `review-requested:@me`), recent and starred repositories from
// `/user/repos` and `/user/starred`. The dashboard model speaks the
// GitLab-shaped `HomeDashboardLoadUpdate`; the loader maps onto it,
// the way G1–G4 map the other seams.

/// The `search/issues` response envelope. Items are the full
/// `GitHubIssue` wire model — `/search/issues` answers both issues
/// and pull requests through it, the same way the list adapters use
/// it — so preview and list loading decode the one shape.
nonisolated struct GitHubSearchWorkItemResponse:
    Decodable,
    Equatable,
    Sendable
{
    var items: [GitHubIssue]

    private enum CodingKeys: String, CodingKey {
        case items
    }
}


nonisolated extension GitHubIssue {
    /// `owner/name` of the repository the issue/PR belongs to, from
    /// the standard web URL (`github.com/owner/name/issues/N`).
    /// Search answers no repository id, so screens build routes
    /// from this path.
    var repositoryPath: String? {
        guard
            let htmlURL,
            htmlURL.host?.lowercased()
                .hasSuffix("github.com") == true,
            var fragments = URLComponents(
                url: htmlURL,
                resolvingAgainstBaseURL: false
            )?.path.split(separator: "/").map(String.init)
        else {
            return nil
        }
        guard fragments.count >= 2 else {
            return nil
        }
        return fragments.prefix(2).joined(separator: "/")
    }
}

/// Stable numeric id derived from a repository path: search
/// items carry no repository id (`owner/name` only) and the
/// issue/PR routes key on one. The resolver's reverse map keeps
/// the path so detail screens resolve the repository back.
nonisolated func gitHubSearchRepositoryID(
    path: String
) -> Int {
    var hasher = Hasher()
    hasher.combine(path)
    return hasher.finalize()
}

/// Sorts `updated_at` descending, the ordering GitLab's dashboard
/// queries ask for; GitHub's search relevance order is not that.
nonisolated func gitHubSortedByUpdatedAtDesc(
    _ issues: [GitHubIssue]
) -> [GitHubIssue] {
    issues.sorted {
        $0.updatedAt > $1.updatedAt
    }
}

/// Home dashboard sections for GitHub. Recent and starred
/// repositories reuse the repository endpoints the project adapter
/// serves; the work sections are two search previews per refresh.
nonisolated struct GitHubHomeDashboardLoader<
    Transport: GitLabHTTPTransport
>:
    HomeDashboardLoading,
    Sendable
{
    static var previewLimit: Int { 3 }
    /// Search previews are small so the search API rate limit (30
    /// per minute) survives a dashboard refresh: two queries per
    /// refresh for the merge-request section plus one for issues.
    static var searchPageSize: Int { 10 }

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
    func load(
        refreshBehavior: GitLabCacheRefreshBehavior,
        onUpdate:
            @escaping @Sendable (
                HomeDashboardLoadUpdate
            ) async -> Void
    )
        async throws(HomeDashboardLoadingError)
    {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await loadCurrentUser(
                    onUpdate: onUpdate
                )
            }
            group.addTask {
                await loadIssuesSection(
                    onUpdate: onUpdate
                )
            }
            group.addTask {
                await loadMergeRequestsSection(
                    onUpdate: onUpdate
                )
            }
            group.addTask {
                await loadRepositoriesSection(
                    path: "user/repos",
                    sort: "pushed",
                    section: .recentProjects,
                    onUpdate: onUpdate
                )
            }
            group.addTask {
                await loadRepositoriesSection(
                    path: "user/starred",
                    sort: nil,
                    section: .starredProjects,
                    onUpdate: onUpdate
                )
            }

            for await _ in group {
                guard !Task.isCancelled else {
                    group.cancelAll()
                    return
                }
            }
        }

        guard !Task.isCancelled else {
            throw .cancelled
        }
    }

    // MARK: Sections

    private func loadCurrentUser(
        onUpdate:
            @escaping @Sendable (
                HomeDashboardLoadUpdate
            ) async -> Void
    ) async {
        do {
            // GitHub's `/user` carries `login` where the GitLab
            // dashboard model reads `username`; the summary wire
            // model decodes it and maps onto the account shape.
            let user = try await client.send(
                GitHubRESTRequest<GitHubUserSummary>.json(
                    path: "user"
                )
            )
            await onUpdate(
                .user(
                    .success(
                        GitLabAuthenticatedUser(
                            id: user.id,
                            username: user.login,
                            name: user.displayName,
                            avatarURL: user.avatarURL
                        )
                    )
                )
            )
        } catch let error as GitHubRESTClientError {
            await onUpdate(.user(.failure(.github(error))))
        } catch {
            await onUpdate(
                .user(.failure(.api(.invalidResponse)))
            )
        }
    }

    private func loadIssuesSection(
        onUpdate:
            @escaping @Sendable (
                HomeDashboardLoadUpdate
            ) async -> Void
    ) async {
        await loadSearchSection(
            query: "assignee:@me is:open type:issue",
            section: .assignedIssues,
            onUpdate: onUpdate
        )
    }

    /// Assigned and review-requested pull requests come from two
    /// queries; the previews merge the way GitLab merges
    /// assigned/created/reviews into one section.
    private func loadMergeRequestsSection(
        onUpdate:
            @escaping @Sendable (
                HomeDashboardLoadUpdate
            ) async -> Void
    ) async {
        do {
            async let assigned = searchIssues(
                query: "assignee:@me is:open type:pr"
            )
            async let reviewRequested = searchIssues(
                query:
                    "review-requested:@me is:open type:pr"
            )
            let (assignedPulls, reviewPulls) = try await (
                assigned,
                reviewRequested
            )
            let previews = HomeDashboardPreview.merge(
                [
                    Self.workPreviews(
                        assignedPulls.filter {
                            $0.isPullRequest
                        }
                    ),
                    Self.workPreviews(
                        reviewPulls.filter {
                            $0.isPullRequest
                        }
                    ),
                ],
                limit: Self.previewLimit
            )
            await onUpdate(
                .section(
                    .assignedMergeRequests,
                    .success(previews)
                )
            )
        } catch let error as ProviderError {
            await onUpdate(
                .section(
                    .assignedMergeRequests,
                    .failure(error)
                )
            )
        } catch {
            await onUpdate(
                .section(
                    .assignedMergeRequests,
                    .failure(.api(.invalidResponse))
                )
            )
        }
    }

    private func loadSearchSection(
        query: String,
        section: HomeDashboardSection,
        onUpdate:
            @escaping @Sendable (
                HomeDashboardLoadUpdate
            ) async -> Void
    ) async {
        do {
            let issues = try await searchIssues(
                query: query
            )
            await onUpdate(
                .section(
                    section,
                    .success(
                        Self.workPreviews(
                            issues.filter {
                                !$0.isPullRequest
                            }
                        )
                    )
                )
            )
        } catch let error as ProviderError {
            await onUpdate(
                .section(
                    section,
                    .failure(error)
                )
            )
        } catch {
            await onUpdate(
                .section(
                    section,
                    .failure(.api(.invalidResponse))
                )
            )
        }
    }

    private func loadRepositoriesSection(
        path: String,
        sort: String?,
        section: HomeDashboardSection,
        onUpdate:
            @escaping @Sendable (
                HomeDashboardLoadUpdate
            ) async -> Void
    ) async {
        var query: [(key: String, value: String)] = [
            ("per_page", String(Self.previewLimit))
        ]
        if let sort {
            query.append(("sort", sort))
        }

        do {
            let repositories = try await client.send(
                GitHubRESTRequest<[GitHubRepository]>
                    .json(
                        path: path,
                        query: query
                    )
            )
            for repository in repositories {
                resolver.remember(
                    repositoryID: repository.id,
                    fullPath: repository.fullName
                )
            }
            await onUpdate(
                .section(
                    section,
                    .success(
                        repositories
                            .prefix(Self.previewLimit)
                            .map(Self.repositoryWorkItem)
                    )
                )
            )
        } catch let error as ProviderError {
            await onUpdate(
                .section(
                    section,
                    .failure(error)
                )
            )
        } catch {
            await onUpdate(
                .section(
                    section,
                    .failure(.api(.invalidResponse))
                )
            )
        }
    }

    // MARK: Requests and mapping

    @concurrent
    private func searchIssues(
        query: String
    ) async throws(ProviderError)
        -> [GitHubIssue]
    {
        let response: GitHubSearchWorkItemResponse
        do {
            response = try await client.send(
                GitHubRESTRequest<
                    GitHubSearchWorkItemResponse
                >.json(
                    path: "search/issues",
                    query: [
                        ("q", query),
                        (
                            "per_page",
                            String(Self.searchPageSize)
                        ),
                    ]
                )
            )
        } catch {
            throw .github(error)
        }

        // The search payloads identify repositories by
        // `owner/name` only and no id, so the numeric routes the
        // detail screens use are derived from the path and
        // remembered for the resolver — one consistent id per path
        // for the session.
        for item in response.items {
            let repositoryID = gitHubSearchRepositoryID(
                path: item.repositoryPath ?? ""
            )
            self.resolver.remember(
                repositoryID: repositoryID,
                fullPath: item.repositoryPath ?? ""
            )
        }

        return response.items
    }



    /// Search previews: newest first, at most `previewLimit` items.
    private static func workPreviews(
        _ items: [GitHubIssue]
    ) -> [GitLabHomeWorkItem] {
        gitHubSortedByUpdatedAtDesc(items)
            .prefix(Self.previewLimit)
            .map(Self.workItem)
    }

    /// Row: title over `owner/name#number`.
    private static func workItem(
        from issue: GitHubIssue
    ) -> GitLabHomeWorkItem {
        let repositoryPath = issue.repositoryPath ?? ""
        return GitLabHomeWorkItem(
            id: "issue:\(repositoryPath):\(issue.number)",
            title: issue.title,
            detail: "\(repositoryPath)#\(issue.number)",
            webURL: issue.htmlURL,
            updatedAt: issue.updatedAt
        )
    }

    /// The section previews carry `GitLabHomeWorkItem`; repository
    /// cards surface the path in the title and the web URL in the
    /// tap, matching `GitLabHomeProject.workItem`.
    private static func repositoryWorkItem(
        _ repository: GitHubRepository
    ) -> GitLabHomeWorkItem {
        GitLabHomeProject(
            id: repository.id,
            name: repository.name,
            nameWithNamespace: repository.fullName,
            pathWithNamespace: repository.fullName,
            webURL: repository.htmlURL
        ).workItem
    }
}
