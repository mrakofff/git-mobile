import Foundation
import Testing
@testable import GitMobile

@Suite("GitLab namespace breadcrumb")
struct GitLabNamespaceBreadcrumbTests {
    @Test("Nested project links every parent group cumulatively")
    func nestedProject() {
        let segments = GitLabNamespaceBreadcrumb.segments(
            for: makeTestProject(
                name: "api",
                nameWithNamespace: "Acme / Mobile / api",
                pathWithNamespace: "acme/mobile/api-ios",
                namespace: namespace(
                    kind: "group",
                    fullPath: "acme/mobile"
                )
            )
        )

        #expect(segments.map(\.title) == ["Acme", "Mobile", "api"])
        #expect(
            segments.map(\.target)
                == [
                    .group(GitLabGroupRoute(fullPath: "acme")),
                    .group(
                        GitLabGroupRoute(fullPath: "acme/mobile")
                    ),
                    .none,
                ]
        )
    }

    @Test("Top-level group project has one link and a plain leaf")
    func topLevelProject() {
        let segments = GitLabNamespaceBreadcrumb.segments(
            for: makeTestProject()
        )

        #expect(segments.map(\.title) == ["Mobile", "Git Mobile"])
        #expect(
            segments.first?.target
                == .group(GitLabGroupRoute(fullPath: "mobile"))
        )
        #expect(segments.last?.target == GitLabBreadcrumbSegment.Target.none)
    }

    @Test("Falls back to path segments when names do not line up")
    func mismatchedNamesFallBackToPaths() {
        let segments = GitLabNamespaceBreadcrumb.segments(
            for: makeTestProject(
                name: "Demo",
                nameWithNamespace: "Odd / Name / With / Extra / Demo",
                pathWithNamespace: "acme/mobile/demo"
            )
        )

        #expect(segments.map(\.title) == ["acme", "mobile", "Demo"])
    }

    @Test("Personal namespace opens the owner profile")
    func personalNamespaceWithOwner() throws {
        var project = makeTestProject(
            name: "linux-setup",
            nameWithNamespace: "Kare / linux-setup",
            pathWithNamespace: "kareiku/linux-setup",
            namespace: namespace(kind: "user", fullPath: "kareiku")
        )
        project.owner = GitLabUserSummary(
            id: 29_876_192,
            username: "kareiku",
            name: "Kare",
            avatarURL: nil
        )

        let segments = GitLabNamespaceBreadcrumb.segments(
            for: project
        )

        #expect(segments.map(\.title) == ["Kare", "linux-setup"])
        guard case let .user(route) = segments[0].target else {
            Issue.record("expected a user target")
            return
        }
        #expect(route.id == 29_876_192)
        #expect(route.username == "kareiku")
        #expect(segments[1].target == GitLabBreadcrumbSegment.Target.none)
    }

    @Test("Personal namespace without a known owner is not a link")
    func personalNamespaceWithoutOwner() {
        let segments = GitLabNamespaceBreadcrumb.segments(
            for: makeTestProject(
                name: "linux-setup",
                nameWithNamespace: "Kare / linux-setup",
                pathWithNamespace: "kareiku/linux-setup",
                namespace: namespace(
                    kind: "user",
                    fullPath: "kareiku"
                )
            )
        )

        #expect(segments.map(\.target) == [.none, .none])
    }

    @Test("Group breadcrumb links parents and leaves the group plain")
    func groupBreadcrumb() {
        let segments = GitLabNamespaceBreadcrumb.segments(
            forGroupPath: "gitlab-org/gitlab-services",
            fullName: "GitLab.org / gitlab-services"
        )

        #expect(
            segments.map(\.title)
                == ["GitLab.org", "gitlab-services"]
        )
        #expect(
            segments.map(\.target)
                == [
                    .group(
                        GitLabGroupRoute(fullPath: "gitlab-org")
                    ),
                    .none,
                ]
        )
    }

    @Test("Top-level group has no links")
    func topLevelGroupBreadcrumb() {
        let segments = GitLabNamespaceBreadcrumb.segments(
            forGroupPath: "acme",
            fullName: nil
        )

        #expect(segments.map(\.title) == ["acme"])
        #expect(segments.map(\.target) == [.none])
    }

    private func namespace(
        kind: String,
        fullPath: String
    ) -> ProjectNamespace {
        ProjectNamespace(
            id: 1,
            name: fullPath,
            path: fullPath,
            kind: kind,
            fullPath: fullPath
        )
    }
}
