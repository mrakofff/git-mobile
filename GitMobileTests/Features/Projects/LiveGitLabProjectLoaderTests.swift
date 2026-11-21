import Foundation
import Testing
@testable import GitMobile

@Suite("Live GitLab project loader")
struct LiveGitLabProjectLoaderTests {
    @Test("Loads both project modes and follows a next-page URL")
    func loadsProjectPages() async throws {
        let project = makeTestProject()
        let nextPageURL = try #require(
            URL(
                string:
                    "https://gitlab.example.com/api/v4/projects?page=2"
            )
        )
        let client = RecordingProjectClient(
            project: GitLabProject(project),
            returnedNextPageURL: nextPageURL
        )
        let loader = LiveGitLabProjectLoader(
            client: client
        )

        let recent = try await loader.loadProjectsPage(
            for: .recent,
            after: nil
        )
        let starred = try await loader.loadProjectsPage(
            for: .starred,
            after: nil
        )
        let nextPage = try await loader.loadProjectsPage(
            for: .recent,
            after: nextPageURL
        )
        let cachedPages = ProjectPageEventCollector()
        try await loader.loadProjectsFirstPage(
            for: .starred,
            refreshBehavior: .ifStale
        ) {
            await cachedPages.append($0)
        }
        let resolvedProject =
            try await loader.loadProject(
                pathWithNamespace:
                    "group/subgroup/project"
            )
        let projectEvents =
            ProjectResponseEventCollector()
        try await loader.loadProject(
            pathWithNamespace:
                "group/subgroup/project",
            refreshBehavior: .ifStale
        ) {
            await projectEvents.append($0)
        }

        #expect(recent.projects == [GitLabProject(project)])
        #expect(recent.nextPageURL == nextPageURL)
        #expect(starred.projects == [GitLabProject(project)])
        #expect(nextPage.projects == [GitLabProject(project)])
        #expect(resolvedProject == GitLabProject(project))
        #expect(
            await cachedPages.events
                .map(\.page.items) == [[GitLabProject(project)]]
        )
        #expect(
            await cachedPages.events
                .map(\.page.nextPageURL)
                == [nextPageURL]
        )
        #expect(
            await cachedPages.events
                .map(\.source)
                == [.cache(.stale)]
        )
        #expect(
            await client.cachePolicies
                == [
                    .projects,
                    .projects,
                ]
        )
        #expect(
            await client.refreshBehaviors
                == [
                    .ifStale,
                    .ifStale,
                ]
        )
        #expect(
            await client.projectPaths
                == [
                    "group/subgroup/project",
                    "group/subgroup/project",
                ]
        )
        #expect(
            await projectEvents.events
                .map(\.value) == [GitLabProject(project)]
        )
        #expect(
            await projectEvents.events
                .map(\.source)
                == [.cache(.stale)]
        )
        #expect(
            await client.pageSources
                == [
                    "initial:projects:membership",
                    "initial:projects:starred",
                    "next:\(nextPageURL.absoluteString)",
                    "initial:projects:starred",
                ]
        )
    }
}

private extension LiveGitLabProjectLoaderTests {
    actor RecordingProjectClient:
        GitLabPaginatedSessionRequestSending
    {
        let project: GitLabProject
        let returnedNextPageURL: URL?
        private(set) var pageSources: [String] = []
        private(set) var cachePolicies:
            [GitLabResponseCachePolicy] = []
        private(set) var refreshBehaviors:
            [CacheRefreshBehavior] = []
        private(set) var projectPaths:
            [String] = []

        init(
            project: GitLabProject,
            returnedNextPageURL: URL?
        ) {
            self.project = project
            self.returnedNextPageURL = returnedNextPageURL
        }

        func send<Response>(
            _ endpoint: GitLabAPIRequest<Response>
        ) async throws(ProviderError) -> Response {
            guard
                endpoint.pathComponents.first
                    == "projects",
                endpoint.pathComponents.count == 2
            else {
                throw .api(.invalidResponse)
            }
            projectPaths.append(
                endpoint.pathComponents[1]
            )
            return project as! Response
        }

        func sendPage<Response>(
            _ page: GitLabAPIPageRequest<Response>
        ) async throws(ProviderError)
            -> GitLabAPIResponse<Response>
        {
            switch page {
            case let .initial(endpoint):
                let filter = endpoint.queryItems.first?.name
                    ?? "missing"
                pageSources.append(
                    "initial:"
                        + endpoint.pathComponents.joined(separator: "/")
                        + ":\(filter)"
                )
            case let .next(url):
                pageSources.append("next:\(url.absoluteString)")
            }

            return GitLabAPIResponse(
                value: [project] as! Response,
                metadata: ResponseMetadata(
                    nextPageURL: returnedNextPageURL
                )
            )
        }

        func loadPage<Response>(
            _ page: GitLabAPIPageRequest<Response>,
            cachePolicy: GitLabResponseCachePolicy,
            refreshBehavior: CacheRefreshBehavior,
            onResponse:
                @escaping @Sendable (
                    APIResponseEvent<Response>
                ) async -> Void
        ) async throws(ProviderError) {
            cachePolicies.append(cachePolicy)
            refreshBehaviors.append(refreshBehavior)
            let response:
                GitLabAPIResponse<Response> =
                    try await sendPage(page)
            await onResponse(
                APIResponseEvent(
                    value: response.value,
                    metadata: response.metadata,
                    source: .cache(.stale)
                )
            )
        }

        func loadResponse<Response>(
            _ endpoint:
                GitLabAPIRequest<Response>,
            cachePolicy:
                GitLabResponseCachePolicy,
            refreshBehavior:
                CacheRefreshBehavior,
            onResponse:
                @escaping @Sendable (
                    APIResponseEvent<
                        Response
                    >
                ) async -> Void
        ) async throws(
            ProviderError
        ) {
            cachePolicies.append(cachePolicy)
            refreshBehaviors.append(
                refreshBehavior
            )
            let value = try await send(endpoint)
            await onResponse(
                APIResponseEvent(
                    value: value,
                    metadata:
                        ResponseMetadata(),
                    source: .cache(.stale)
                )
            )
        }
    }

    actor ProjectPageEventCollector {
        private(set) var events:
            [ResourcePageEvent<GitLabProject>] = []

        func append(
            _ event:
                ResourcePageEvent<GitLabProject>
        ) {
            events.append(event)
        }
    }

    actor ProjectResponseEventCollector {
        private(set) var events:
            [
                APIResponseEvent<GitLabProject>
            ] = []

        func append(
            _ event:
                APIResponseEvent<GitLabProject>
        ) {
            events.append(event)
        }
    }
}
