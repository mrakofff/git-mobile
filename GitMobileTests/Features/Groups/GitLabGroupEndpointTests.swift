import Foundation
import Testing
@testable import GitMobile

@Suite("GitLab group endpoints")
struct GitLabGroupEndpointTests {
    @Test("Encodes a nested full path as one group identifier")
    func buildsGroupRequest() throws {
        let endpoint = GitLabGroupEndpoints.group(
            path: "gitlab-org/gitlab-services"
        )

        #expect(endpoint.requiredAccess == .read)
        #expect(
            try url(endpoint)
                == "https://gitlab.example.com/api/v4/"
                + "groups/gitlab-org%2Fgitlab-services"
        )
    }

    @Test("Lists direct subgroups by name")
    func buildsSubgroupsRequest() throws {
        #expect(
            try url(
                GitLabGroupEndpoints.subgroups(
                    path: "gitlab-org/gitlab-services"
                )
            )
                == "https://gitlab.example.com/api/v4/"
                + "groups/gitlab-org%2Fgitlab-services/subgroups"
                + "?order_by=name&sort=asc&per_page=20"
        )
    }

    @Test("Lists direct projects by recent activity")
    func buildsProjectsRequest() throws {
        #expect(
            try url(
                GitLabGroupEndpoints.projects(
                    path: "gitlab-org/gitlab-services"
                )
            )
                == "https://gitlab.example.com/api/v4/"
                + "groups/gitlab-org%2Fgitlab-services/projects"
                + "?order_by=last_activity_at&sort=desc"
                + "&simple=true&per_page=20"
        )
    }

    private func url<Response>(
        _ endpoint: GitLabAPIRequest<Response>
    ) throws -> String {
        let request = try GitLabRequestBuilder(
            host: GitLabHost("gitlab.example.com"),
            authorization: .personalAccessToken("pat-secret")
        ).build(endpoint)
        return try #require(request.url).absoluteString
    }
}
