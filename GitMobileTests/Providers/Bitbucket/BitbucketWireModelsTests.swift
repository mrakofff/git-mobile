import Foundation
import Testing

@testable import GitMobile

/// Synthetic fixtures shaped like live Bitbucket Cloud responses
/// (see docs/BITBUCKET_PROVIDER_RESEARCH.md, verification log). All
/// uuids, names and emails are made up.
@Suite("Bitbucket wire models")
struct BitbucketWireModelsTests {
    private static func decode<Value: Decodable>(
        _ type: Value.Type,
        _ json: String
    ) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .customBitbucketISO8601
        return try decoder.decode(Value.self, from: Data(json.utf8))
    }

    // MARK: - User & workspaces

    @Test("User decodes the /user shape")
    func userDecodes() throws {
        let json = """
        {
          "type": "user",
          "uuid": "{11111111-1111-4111-8111-111111111111}",
          "account_id": "000000:00000000-0000-4000-8000-000000000000",
          "display_name": "Test User",
          "nickname": "testuser",
          "username": "testuser",
          "account_status": "active",
          "created_on": "2026-01-02T03:04:05.123456+00:00",
          "has_2fa_enabled": false,
          "is_staff": false,
          "location": null,
          "links": {
            "avatar": {"href": "https://example.invalid/avatar/TU.png"},
            "html": {"href": "https://bitbucket.org/%7B11111111%7D/"},
            "hooks": {"href": "https://api.bitbucket.org/2.0/workspaces/x/hooks"},
            "self": {"href": "https://api.bitbucket.org/2.0/users/x"}
          }
        }
        """

        let user = try Self.decode(BitbucketUser.self, json)

        #expect(user.uuid == "{11111111-1111-4111-8111-111111111111}")
        #expect(user.accountID == "000000:00000000-0000-4000-8000-000000000000")
        #expect(user.displayName == "Test User")
        #expect(user.nickname == "testuser")
        #expect(user.username == "testuser")
        #expect(user.avatarURL?.absoluteString == "https://example.invalid/avatar/TU.png")
        #expect(user.htmlURL != nil)
    }

    @Test("User tolerates a minimal object")
    func userToleratesMissingFields() throws {
        let user = try Self.decode(
            BitbucketUser.self,
            #"{"uuid": "{22222222-2222-4222-8222-222222222222}"}"#
        )

        #expect(user.displayName == nil)
        #expect(user.username == nil)
        #expect(user.avatarURL == nil)
    }

    @Test("Workspace access page decodes values and the envelope")
    func workspaceAccessPageDecodes() throws {
        let json = """
        {
          "pagelen": 10,
          "page": 1,
          "size": 2,
          "values": [
            {
              "type": "workspace_access",
              "administrator": true,
              "workspace": {
                "type": "workspace",
                "uuid": "{33333333-3333-4333-8333-333333333333}",
                "slug": "test-workspace",
                "name": "Test Workspace",
                "links": {"avatar": {"href": "https://example.invalid/ws.png"}}
              }
            },
            {
              "type": "workspace_access",
              "workspace": {"slug": "bare"}
            }
          ]
        }
        """

        let page = try Self.decode(
            BitbucketPage<BitbucketWorkspaceAccess>.self,
            json
        )

        #expect(page.values.count == 2)
        #expect(page.pagelen == 10)
        #expect(page.size == 2)
        #expect(page.next == nil)
        #expect(page.values[0].administrator)
        #expect(page.values[0].workspace.slug == "test-workspace")
        #expect(page.values[0].workspace.name == "Test Workspace")
        #expect(page.values[0].workspace.avatarURL != nil)
        // Minimal item: not an administrator, no uuid/name.
        #expect(page.values[1].administrator == false)
        #expect(page.values[1].workspace.slug == "bare")
        #expect(page.values[1].workspace.uuid == nil)
    }

    // MARK: - Repository

    @Test("Repository decodes with mainbranch")
    func repositoryDecodesWithMainBranch() throws {
        let json = """
        {
          "type": "repository",
          "uuid": "{44444444-4444-4444-8444-444444444444}",
          "slug": "test-repo",
          "full_name": "test-workspace/test-repo",
          "name": "Test Repo",
          "description": "A repository",
          "is_private": true,
          "scm": "git",
          "language": "swift",
          "size": 12345,
          "created_on": "2026-01-02T03:04:05.123456+00:00",
          "updated_on": "2026-11-25T13:39:29+00:00",
          "mainbranch": {"name": "main", "type": "branch"},
          "has_issues": false,
          "has_wiki": false,
          "fork_policy": "no_public_forks",
          "owner": {
            "type": "team",
            "uuid": "{55555555-5555-4555-8555-555555555555}",
            "display_name": "Test Workspace",
            "links": {"avatar": {"href": "https://example.invalid/o.png"}}
          },
          "workspace": {
            "type": "workspace",
            "uuid": "{33333333-3333-4333-8333-333333333333}",
            "slug": "test-workspace",
            "name": "Test Workspace"
          },
          "project": {"type": "project", "key": "PRJ", "name": "Project"},
          "links": {
            "html": {"href": "https://bitbucket.org/test-workspace/test-repo"},
            "avatar": {"href": "https://example.invalid/r.png"},
            "clone": [{"name": "https", "href": "https://example.invalid/x.git"}]
          },
          "website": null,
          "enforced_signed_commits": false
        }
        """

        let repository = try Self.decode(BitbucketRepository.self, json)

        #expect(repository.uuid == "{44444444-4444-4444-8444-444444444444}")
        #expect(repository.slug == "test-repo")
        #expect(repository.fullName == "test-workspace/test-repo")
        #expect(repository.name == "Test Repo")
        #expect(repository.projectDescription == "A repository")
        #expect(repository.isPrivate)
        #expect(repository.language == "swift")
        #expect(repository.size == 12345)
        #expect(repository.createdOn != nil)
        #expect(repository.updatedOn?.timeIntervalSince1970 == 1_795_613_969)
        #expect(repository.mainBranchName == "main")
        #expect(repository.owner?.displayName == "Test Workspace")
        #expect(repository.workspace?.slug == "test-workspace")
        #expect(repository.projectKey == "PRJ")
        #expect(repository.projectName == "Project")
        #expect(repository.isFork == false)
        #expect(repository.htmlURL?.absoluteString == "https://bitbucket.org/test-workspace/test-repo")
        #expect(repository.avatarURL != nil)
    }

    @Test("Repository without mainbranch (empty repo) and a fork parent")
    func repositoryDecodesWithoutMainBranch() throws {
        let json = """
        {
          "uuid": "{66666666-6666-4666-8666-666666666666}",
          "slug": "empty-repo",
          "full_name": "test-workspace/empty-repo",
          "parent": {
            "uuid": "{77777777-7777-4777-8777-777777777777}",
            "slug": "upstream",
            "full_name": "other/upstream"
          }
        }
        """

        let repository = try Self.decode(BitbucketRepository.self, json)

        #expect(repository.mainBranchName == nil)
        #expect(repository.name == "empty-repo")
        #expect(repository.isPrivate == false)
        #expect(repository.projectDescription == nil)
        #expect(repository.language == nil)
        #expect(repository.updatedOn == nil)
        #expect(repository.owner == nil)
        #expect(repository.htmlURL == nil)
        #expect(repository.isFork)

        // `"mainbranch": null` is the same as absent.
        let nullBranch = try Self.decode(
            BitbucketRepository.self,
            """
            {"uuid":"{1}","slug":"s","full_name":"w/s","mainbranch":null,"parent":null}
            """
        )
        #expect(nullBranch.mainBranchName == nil)
        #expect(nullBranch.isFork == false)
    }

    // MARK: - Source

    @Test("src directory page decodes files and directories")
    func sourceDirectoryDecodes() throws {
        let json = """
        {
          "pagelen": 100,
          "page": "ByUK",
          "values": [
            {
              "type": "commit_directory",
              "path": "Sources",
              "commit": {"type": "commit", "hash": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},
              "links": {"self": {"href": "https://api.bitbucket.org/2.0/x"}}
            },
            {
              "type": "commit_file",
              "path": "Sources/App.swift",
              "commit": {"hash": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},
              "size": 1234,
              "attributes": [],
              "mimetype": null,
              "escaped_path": "Sources/App.swift"
            },
            {
              "type": "commit_file",
              "path": "logo.png",
              "size": 99,
              "attributes": ["binary", "lfs"]
            }
          ],
          "next": "https://api.bitbucket.org/2.0/repositories/w/r/src/aaa/?pagelen=100&page=ByUK"
        }
        """

        let page = try Self.decode(
            BitbucketPage<BitbucketSourceEntry>.self,
            json
        )

        #expect(page.values.count == 3)
        // A non-numeric envelope `page` is tolerated, not fatal.
        #expect(page.page == nil)
        #expect(page.next != nil)

        let directory = page.values[0]
        #expect(directory.isDirectory)
        #expect(!directory.isFile)
        #expect(directory.size == nil)
        #expect(directory.attributes.isEmpty)
        #expect(directory.commitHash == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")

        let file = page.values[1]
        #expect(file.isFile)
        #expect(file.name == "App.swift")
        #expect(file.size == 1234)
        #expect(file.mimetype == nil)

        let binary = page.values[2]
        #expect(binary.attributes == ["binary", "lfs"])
        #expect(binary.commitHash == nil)
    }

    @Test("src ?format=meta decodes the file metadata")
    func sourceMetaDecodes() throws {
        let json = """
        {
          "path": "docs/guide.md",
          "commit": {"type": "commit", "hash": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"},
          "type": "commit_file",
          "attributes": [],
          "escaped_path": "docs/guide.md",
          "size": 2048,
          "mimetype": "text/markdown",
          "links": {"self": {"href": "https://api.bitbucket.org/2.0/x"}},
          "has_malware_warning": false
        }
        """

        let meta = try Self.decode(BitbucketSourceEntry.self, json)

        #expect(meta.isFile)
        #expect(meta.path == "docs/guide.md")
        #expect(meta.name == "guide.md")
        #expect(meta.size == 2048)
        #expect(meta.mimetype == "text/markdown")
        #expect(meta.hasMalwareWarning == false)
        #expect(meta.commitHash == "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")
    }

    // MARK: - Commits

    @Test("Commit decodes with a linked author.user")
    func commitDecodesWithAuthorUser() throws {
        let json = """
        {
          "type": "commit",
          "hash": "cccccccccccccccccccccccccccccccccccccccc",
          "date": "2026-11-25T13:39:29+00:00",
          "message": "Fix sign-in crash\\n\\nLonger body here\\n",
          "summary": {"raw": "Fix sign-in crash", "markup": "markdown", "html": "<p>x</p>"},
          "author": {
            "type": "author",
            "raw": "Test Author <author@example.invalid>",
            "user": {
              "type": "user",
              "uuid": "{88888888-8888-4888-8888-888888888888}",
              "display_name": "Test Author",
              "nickname": "tauthor",
              "account_id": "000000:11111111-1111-4111-8111-111111111111",
              "links": {"avatar": {"href": "https://example.invalid/a.png"}}
            }
          },
          "parents": [
            {"type": "commit", "hash": "dddddddddddddddddddddddddddddddddddddddd"},
            {"type": "commit", "hash": "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"}
          ],
          "links": {"html": {"href": "https://bitbucket.org/w/r/commits/cccc"}},
          "repository": {"slug": "r"}
        }
        """

        let commit = try Self.decode(BitbucketCommit.self, json)

        #expect(commit.hash == "cccccccccccccccccccccccccccccccccccccccc")
        #expect(commit.date?.timeIntervalSince1970 == 1_795_613_969)
        #expect(commit.title == "Fix sign-in crash")
        #expect(commit.authorRaw == "Test Author <author@example.invalid>")
        #expect(commit.authorUser?.displayName == "Test Author")
        #expect(commit.authorUser?.avatarURL != nil)
        #expect(commit.parentHashes.count == 2)
        #expect(commit.htmlURL != nil)
    }

    @Test("Commit without author.user keeps the raw author")
    func commitDecodesWithoutAuthorUser() throws {
        let json = """
        {
          "hash": "ffffffffffffffffffffffffffffffffffffffff",
          "date": "2026-11-25T13:39:29+00:00",
          "message": "Unlinked author",
          "author": {"type": "author", "raw": "Someone <someone@example.invalid>"},
          "parents": []
        }
        """

        let commit = try Self.decode(BitbucketCommit.self, json)

        #expect(commit.authorUser == nil)
        #expect(commit.authorRaw == "Someone <someone@example.invalid>")
        #expect(commit.parentHashes.isEmpty)
        #expect(commit.htmlURL == nil)
    }

    @Test("Commit tolerates a missing author, date and message")
    func commitToleratesBareObject() throws {
        let commit = try Self.decode(
            BitbucketCommit.self,
            #"{"hash": "abc"}"#
        )

        #expect(commit.authorRaw == nil)
        #expect(commit.authorUser == nil)
        #expect(commit.date == nil)
        #expect(commit.title == "(no commit message)")
    }

    // MARK: - Branches & tags

    @Test("Branch decodes its target commit and has no protected flag")
    func branchDecodes() throws {
        let json = """
        {
          "type": "branch",
          "name": "main",
          "default_merge_strategy": "merge_commit",
          "merge_strategies": ["merge_commit", "squash"],
          "sync_strategies": ["merge_commit", "rebase"],
          "links": {"html": {"href": "https://bitbucket.org/w/r/branch/main"}},
          "target": {
            "type": "commit",
            "hash": "1111111111111111111111111111111111111111",
            "date": "2026-11-25T13:39:29+00:00",
            "message": "Tip commit",
            "author": {"raw": "Test <t@example.invalid>"},
            "parents": [{"hash": "2222222222222222222222222222222222222222"}]
          }
        }
        """

        let branch = try Self.decode(BitbucketBranch.self, json)

        #expect(branch.name == "main")
        #expect(branch.commitHash == "1111111111111111111111111111111111111111")
        #expect(branch.target?.title == "Tip commit")
        #expect(branch.target?.date != nil)
    }

    @Test("Branch without a usable target still decodes")
    func branchToleratesMissingTarget() throws {
        let branch = try Self.decode(
            BitbucketBranch.self,
            #"{"name": "feature/x"}"#
        )

        #expect(branch.name == "feature/x")
        #expect(branch.commitHash == nil)
    }

    @Test("Tag decodes annotated and lightweight shapes")
    func tagDecodes() throws {
        let annotated = try Self.decode(
            BitbucketTag.self,
            """
            {
              "type": "tag",
              "name": "v1.0.0",
              "message": "Release 1.0.0",
              "date": "2026-11-25T13:39:29+00:00",
              "tagger": {"raw": "Test <t@example.invalid>"},
              "target": {"type": "commit", "hash": "3333333333333333333333333333333333333333"}
            }
            """
        )
        #expect(annotated.name == "v1.0.0")
        #expect(annotated.message == "Release 1.0.0")
        #expect(annotated.date?.timeIntervalSince1970 == 1_795_613_969)
        #expect(annotated.commitHash == "3333333333333333333333333333333333333333")

        let lightweight = try Self.decode(
            BitbucketTag.self,
            #"{"name": "v0.1", "target": {"hash": "4444"}}"#
        )
        #expect(lightweight.message == nil)
        #expect(lightweight.date == nil)
        #expect(lightweight.commitHash == "4444")
    }

    // MARK: - Diffstat

    @Test("Diffstat decodes modified, added, removed and renamed files")
    func diffStatDecodes() throws {
        let json = """
        {
          "pagelen": 500,
          "page": 1,
          "size": 4,
          "values": [
            {
              "type": "diffstat",
              "status": "modified",
              "lines_added": 3,
              "lines_removed": 1,
              "old": {"path": "a.swift", "type": "commit_file", "escaped_path": "a.swift"},
              "new": {"path": "a.swift", "type": "commit_file", "escaped_path": "a.swift"}
            },
            {
              "type": "diffstat",
              "status": "added",
              "lines_added": 10,
              "lines_removed": 0,
              "old": null,
              "new": {"path": "b.swift", "type": "commit_file"}
            },
            {
              "type": "diffstat",
              "status": "removed",
              "lines_added": 0,
              "lines_removed": 7,
              "old": {"path": "c.swift", "type": "commit_file"},
              "new": null
            },
            {
              "type": "diffstat",
              "status": "renamed",
              "lines_added": 0,
              "lines_removed": 0,
              "old": {"path": "d.swift"},
              "new": {"path": "e.swift"}
            }
          ]
        }
        """

        let page = try Self.decode(
            BitbucketPage<BitbucketDiffStat>.self,
            json
        )
        let stats = page.values

        #expect(stats.count == 4)
        #expect(stats[0].status == "modified")
        #expect(stats[0].linesAdded == 3)
        #expect(stats[0].linesRemoved == 1)
        #expect(stats[0].path == "a.swift")
        #expect(stats[1].oldPath == nil)
        #expect(stats[1].newPath == "b.swift")
        #expect(stats[2].newPath == nil)
        #expect(stats[2].path == "c.swift")
        #expect(stats[3].oldPath == "d.swift")
        #expect(stats[3].newPath == "e.swift")
    }

    @Test("Diffstat tolerates missing counts")
    func diffStatToleratesMissingFields() throws {
        let stat = try Self.decode(
            BitbucketDiffStat.self,
            #"{"status": "modified", "new": {"path": "x"}}"#
        )

        #expect(stat.linesAdded == 0)
        #expect(stat.linesRemoved == 0)
        #expect(stat.path == "x")
    }
}
