#if DEBUG
    import SwiftUI

    /// Launch with `group_fixture` for the group screen,
    /// `breadcrumb_fixture` for a nested project header, or
    /// `breadcrumb_user_fixture` for a personal-namespace project.
    struct GitLabGroupFixtureView: View {
        private let accountID = GitLabAccountID(
            host: try! GitLabHost("gitlab.example.com"),
            userID: 7
        )
        @State private var appSession = AppSession(
            credentialStore: KeychainGitLabCredentialStore(),
            accountIndexStore:
                UserDefaultsGitLabAccountIndexStore(),
            responseCache: FileGitLabResponseCache(),
            discussionDraftStore:
                FileGitLabDiscussionDraftStore(),
            resourceEditDraftStore:
                FileGitLabResourceEditDraftStore(),
            issueCreationDraftStore:
                FileGitLabIssueCreationDraftStore()
        )

        var body: some View {
            NavigationStack {
                root
                    .navigationDestination(
                        for: GitLabNativeRoute.self
                    ) { route in
                        switch route {
                        case let .group(groupRoute):
                            groupView(groupRoute)
                        default:
                            Text("Opens \(String(describing: route))")
                                .padding()
                        }
                    }
            }
        }

        @ViewBuilder
        private var root: some View {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("breadcrumb_user_fixture") {
                header(Self.personalProject)
            } else if arguments.contains("breadcrumb_fixture") {
                header(Self.nestedProject)
            } else {
                groupView(
                    GitLabGroupRoute(
                        fullPath: "gitlab-org/gitlab-services"
                    )
                )
            }
        }

        private func groupView(
            _ route: GitLabGroupRoute
        ) -> some View {
            GitLabGroupView(
                route: route,
                loader: GitLabGroupFixtureLoader(),
                accountID: accountID,
                appSession: appSession
            )
        }

        private func header(_ project: Project) -> some View {
            ScrollView {
                GitLabProjectSummaryCard(
                    project: project,
                    showsBreadcrumb: true
                )
                .padding(20)
            }
            .background(Color.appCanvas)
            .navigationTitle("Project")
            .navigationBarTitleDisplayMode(.inline)
        }

        private static let nestedProject = Project(
            id: 43_521_838,
            name: "version-gitlab-com",
            nameWithNamespace:
                "GitLab.org / gitlab-services / version-gitlab-com",
            pathWithNamespace:
                "gitlab-org/gitlab-services/version.gitlab.com",
            webURL: nil,
            readmeURL: nil,
            avatarURL: nil,
            starCount: 3,
            lastActivityAt: Date(timeIntervalSince1970: 1_795_000_000),
            defaultBranch: "main",
            visibility: .publicAccess,
            namespace: ProjectNamespace(
                id: 5_387_503,
                name: "gitlab-services",
                path: "gitlab-services",
                kind: "group",
                fullPath: "gitlab-org/gitlab-services"
            ),
            issuesAccessLevel: .enabled,
            mergeRequestsAccessLevel: .enabled,
            projectDescription:
                "Check for latest GitLab version.",
            forksCount: 7
        )

        private static let personalProject = Project(
            id: 80_946_951,
            name: "linux-setup",
            nameWithNamespace: "Kare / linux-setup",
            pathWithNamespace: "kareiku/linux-setup",
            webURL: nil,
            readmeURL: nil,
            avatarURL: nil,
            starCount: 0,
            lastActivityAt: Date(timeIntervalSince1970: 1_795_000_000),
            defaultBranch: "main",
            visibility: .publicAccess,
            namespace: ProjectNamespace(
                id: 114_329_011,
                name: "Kare",
                path: "kareiku",
                kind: "user",
                fullPath: "kareiku"
            ),
            issuesAccessLevel: .enabled,
            mergeRequestsAccessLevel: .enabled,
            forksCount: 0,
            owner: GitLabUserSummary(
                id: 29_876_192,
                username: "kareiku",
                name: "Kare",
                avatarURL: nil
            )
        )
    }

    private nonisolated struct GitLabGroupFixtureLoader:
        GitLabGroupLoading
    {
        private static func group(path: String) -> GitLabGroup {
            let name = path.split(separator: "/").last
                .map(String.init) ?? path
            return GitLabGroup(
                id: 5_387_503,
                name: name,
                path: name,
                fullName: path == "gitlab-org/gitlab-services"
                    ? "GitLab.org / gitlab-services"
                    : nil,
                fullPath: path,
                description:
                    "Public facing services deployed using AutoDevops and Kubernetes",
                visibility: .publicAccess,
                avatarURL: nil,
                webURL: nil,
                parentID: 9970
            )
        }

        private static let subgroups = [
            GitLabGroup(
                id: 11,
                name: "review-apps",
                path: "review-apps",
                fullName: "GitLab.org / gitlab-services / review-apps",
                fullPath: "gitlab-org/gitlab-services/review-apps",
                description: "Ephemeral review environments",
                visibility: .publicAccess,
                avatarURL: nil,
                webURL: nil,
                parentID: 5_387_503
            ),
            GitLabGroup(
                id: 12,
                name: "Runners",
                path: "runners",
                fullName: "GitLab.org / gitlab-services / Runners",
                fullPath: "gitlab-org/gitlab-services/runners",
                description: nil,
                visibility: .privateAccess,
                avatarURL: nil,
                webURL: nil,
                parentID: 5_387_503
            ),
        ]

        private static let projects = [
            Project(
                id: 43_521_838,
                name: "version-gitlab-com",
                nameWithNamespace:
                    "GitLab.org / gitlab-services / version-gitlab-com",
                pathWithNamespace:
                    "gitlab-org/gitlab-services/version.gitlab.com",
                webURL: nil,
                readmeURL: nil,
                avatarURL: nil,
                starCount: 3,
                lastActivityAt: Date(
                    timeIntervalSince1970: 1_795_000_000
                ),
                defaultBranch: "main",
                visibility: .publicAccess,
                namespace: nil,
                issuesAccessLevel: nil,
                mergeRequestsAccessLevel: nil
            ),
        ]

        func loadGroup(
            path: String
        ) async throws(ProviderError) -> GitLabGroup {
            Self.group(path: path)
        }

        func loadGroup(
            path: String,
            refreshBehavior: CacheRefreshBehavior,
            onResponse:
                @escaping @Sendable (
                    APIResponseEvent<GitLabGroup>
                ) async -> Void
        ) async throws(ProviderError) {
            await onResponse(
                APIResponseEvent(
                    value: Self.group(path: path),
                    metadata: ResponseMetadata(),
                    source: .network
                )
            )
        }

        func loadSubgroupsPage(
            path: String,
            after nextPageURL: URL?
        ) async throws(ProviderError) -> ResourcePage<GitLabGroup> {
            ResourcePage(items: Self.subgroups, nextPageURL: nil)
        }

        func loadSubgroupsFirstPage(
            path: String,
            refreshBehavior: CacheRefreshBehavior,
            onPage:
                @escaping @Sendable (
                    ResourcePageEvent<GitLabGroup>
                ) async -> Void
        ) async throws(ProviderError) {
            await onPage(
                ResourcePageEvent(
                    page: try await loadSubgroupsPage(
                        path: path,
                        after: nil
                    ),
                    source: .network
                )
            )
        }

        func loadProjectsPage(
            path: String,
            after nextPageURL: URL?
        ) async throws(ProviderError) -> ResourcePage<Project> {
            ResourcePage(items: Self.projects, nextPageURL: nil)
        }

        func loadProjectsFirstPage(
            path: String,
            refreshBehavior: CacheRefreshBehavior,
            onPage:
                @escaping @Sendable (
                    ResourcePageEvent<Project>
                ) async -> Void
        ) async throws(ProviderError) {
            await onPage(
                ResourcePageEvent(
                    page: try await loadProjectsPage(
                        path: path,
                        after: nil
                    ),
                    source: .network
                )
            )
        }
    }
#endif
