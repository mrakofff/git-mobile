import Foundation
import Testing
@testable import GitMobile

/// JSON below is trimmed from real gitlab.com responses
/// (`GET /groups/gitlab-org%2Fgitlab-services`,
/// `GET /groups/.../projects?simple=true` and
/// `GET /projects/kareiku%2Flinux-setup`), keeping a few fields the
/// client does not read to prove the reader is tolerant.
@Suite("GitLab group contract")
struct GitLabGroupContractTests {
    @Test("Decodes a nested group and ignores unknown fields")
    func decodesGroup() throws {
        let group = try decode(GitLabGroup.self, groupJSON)

        #expect(group.id == 5_387_503)
        #expect(group.name == "gitlab-services")
        #expect(group.fullName == "GitLab.org / gitlab-services")
        #expect(group.fullPath == "gitlab-org/gitlab-services")
        #expect(group.parentID == 9970)
        #expect(group.visibility == .publicAccess)
        #expect(group.safeAvatarURL?.scheme == "https")
        #expect(
            group.trimmedDescription
                == "Public facing services deployed using AutoDevops and Kubernetes"
        )
        #expect(
            group.route
                == GitLabGroupRoute(
                    fullPath: "gitlab-org/gitlab-services"
                )
        )
    }

    @Test("Decodes a group with only the required fields")
    func decodesMinimalGroup() throws {
        let group = try decode(
            GitLabGroup.self,
            #"{"id":1,"name":"Solo","path":"solo","full_path":"solo"}"#
        )

        #expect(group.fullName == nil)
        #expect(group.visibility == nil)
        #expect(group.parentID == nil)
        #expect(group.trimmedDescription == nil)
        #expect(group.avatarMark == "S")
    }

    @Test("Decodes a group project from the simple listing")
    func decodesGroupProject() throws {
        let project = Project(
            try decode(GitLabProject.self, groupProjectJSON)
        )

        #expect(project.name == "version-gitlab-com")
        #expect(
            project.pathWithNamespace
                == "gitlab-org/gitlab-services/version.gitlab.com"
        )
        #expect(project.namespace?.kind == "group")
        #expect(project.owner == nil)
    }

    @Test("Carries the owner of a personal-namespace project")
    func decodesPersonalProjectOwner() throws {
        let project = Project(
            try decode(GitLabProject.self, personalProjectJSON)
        )

        #expect(project.namespace?.kind == "user")
        #expect(project.owner?.id == 29_876_192)
        #expect(project.owner?.username == "kareiku")
        #expect(
            GitLabProject(project).owner?.username == "kareiku"
        )
    }

    private func decode<Value: Decodable>(
        _ type: Value.Type,
        _ json: String
    ) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: Data(json.utf8))
    }

    private let groupJSON = """
        {
          "id": 5387503,
          "web_url": "https://gitlab.com/groups/gitlab-org/gitlab-services",
          "name": "gitlab-services",
          "path": "gitlab-services",
          "description": "Public facing services deployed using AutoDevops and Kubernetes",
          "visibility": "public",
          "avatar_url": "https://gitlab.com/uploads/-/system/group/avatar/5387503/images.png?v=1701879326",
          "full_name": "GitLab.org / gitlab-services",
          "full_path": "gitlab-org/gitlab-services",
          "parent_id": 9970,
          "default_branch": null,
          "lfs_enabled": true,
          "organization_id": 1
        }
        """

    private let groupProjectJSON = """
        {
          "id": 43521838,
          "description": "Check for latest GitLab version.",
          "name": "version-gitlab-com",
          "name_with_namespace": "GitLab.org / gitlab-services / version-gitlab-com",
          "path": "version.gitlab.com",
          "path_with_namespace": "gitlab-org/gitlab-services/version.gitlab.com",
          "default_branch": "main",
          "web_url": "https://gitlab.com/gitlab-org/gitlab-services/version.gitlab.com",
          "forks_count": 7,
          "star_count": 3,
          "last_activity_at": "2026-11-20T20:23:15.658Z",
          "visibility": "public",
          "namespace": {
            "id": 5387503,
            "name": "gitlab-services",
            "path": "gitlab-services",
            "kind": "group",
            "full_path": "gitlab-org/gitlab-services",
            "parent_id": 9970
          }
        }
        """

    private let personalProjectJSON = """
        {
          "id": 80946951,
          "name": "linux-setup",
          "name_with_namespace": "Kare / linux-setup",
          "path_with_namespace": "kareiku/linux-setup",
          "web_url": "https://gitlab.com/kareiku/linux-setup",
          "star_count": 0,
          "last_activity_at": "2026-11-22T00:53:22.361Z",
          "visibility": "public",
          "namespace": {
            "id": 114329011,
            "name": "Kare",
            "path": "kareiku",
            "kind": "user",
            "full_path": "kareiku",
            "parent_id": null
          },
          "owner": {
            "id": 29876192,
            "username": "kareiku",
            "public_email": "",
            "name": "Kare",
            "state": "active",
            "locked": false,
            "avatar_url": "https://gitlab.com/uploads/-/system/user/avatar/29876192/avatar.png",
            "web_url": "https://gitlab.com/kareiku"
          },
          "default_branch": "main",
          "forks_count": 0
        }
        """
}
