import Foundation
import Testing

@testable import GitMobile

@Suite("GitHub wire models")
struct GitHubWireModelsTests {
    private static func decode<Value: Decodable>(
        _ type: Value.Type,
        _ json: String
    ) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .customGitHubISO8601
        return try decoder.decode(
            Value.self,
            from: Data(json.utf8)
        )
    }

    // MARK: - Repository

    @Test("Repository decodes the /user/repos item shape")
    func repositoryDecodes() throws {
        let json = """
        {
          "id": 1296269,
          "name": "hello-world",
          "full_name": "octocat/hello-world",
          "owner": {
            "id": 1,
            "login": "octocat",
            "avatar_url": "https://avatars.githubusercontent.com/u/1?v=4"
          },
          "private": false,
          "html_url": "https://github.com/octocat/hello-world",
          "description": "My first repository!",
          "language": "Swift",
          "stargazers_count": 42,
          "default_branch": "main",
          "fork": false,
          "archived": false,
          "pushed_at": "2026-07-27T16:12:45Z",
          "updated_at": "2026-07-27T16:12:45.123Z"
        }
        """

        let repository = try Self.decode(
            GitHubRepository.self,
            json
        )

        #expect(repository.id == 1296269)
        #expect(repository.name == "hello-world")
        #expect(repository.fullName == "octocat/hello-world")
        #expect(repository.owner.login == "octocat")
        #expect(repository.isPrivate == false)
        #expect(repository.language == "Swift")
        #expect(repository.starCount == 42)
        #expect(repository.defaultBranch == "main")
        #expect(repository.fork == false)
        #expect(repository.archived == false)
        #expect(repository.pushedAt != nil)
        #expect(repository.updatedAt != nil)
    }

    @Test("Repository tolerates missing optional fields")
    func repositoryToleratesMissingOptionals() throws {
        let json = """
        {
          "id": 99,
          "name": "minimal",
          "full_name": "someone/minimal",
          "owner": {"id": 2, "login": "someone"}
        }
        """

        let repository = try Self.decode(
            GitHubRepository.self,
            json
        )

        #expect(repository.isPrivate == false)
        #expect(repository.htmlURL == nil)
        #expect(repository.projectDescription == nil)
        #expect(repository.language == nil)
        #expect(repository.starCount == 0)
        #expect(repository.defaultBranch == nil)
        #expect(repository.pushedAt == nil)
        #expect(repository.updatedAt == nil)
    }

    // MARK: - Commit

    @Test("Commit decodes the list-item shape with signatures")
    func commitDecodesWithSignatures() throws {
        let json = """
        {
          "sha": "9c008ba4d6b161f1e6f1a0b1f110f1b2d0d1f0a1",
          "commit": {
            "message": "Fix sign-in crash\\n\\nLonger body here",
            "author": {
              "name": "Octo Cat",
              "email": "octo@example.com",
              "date": "2026-07-27T16:12:45Z"
            },
            "committer": {
              "name": "Git Bot",
              "email": "bot@example.com",
              "date": "2026-07-28T10:00:00Z"
            }
          },
          "author": {
            "id": 1,
            "login": "octocat",
            "avatar_url": "https://avatars.githubusercontent.com/u/1"
          },
          "parents": [
            {"sha": "aaa"},
            {"sha": "bbb"}
          ],
          "html_url":
            "https://github.com/octocat/hello-world/commit/9c00",
          "url": "ignored"
        }
        """

        let commit = try Self.decode(GitHubCommit.self, json)

        #expect(commit.sha == "9c008ba4d6b161f1e6f1a0b1f110f1b2d0d1f0a1")
        #expect(commit.title == "Fix sign-in crash")
        #expect(commit.authorName == "Octo Cat")
        #expect(commit.authorEmail == "octo@example.com")
        #expect(commit.authorDate != nil)
        #expect(commit.committerName == "Git Bot")
        #expect(commit.parentSHAs == ["aaa", "bbb"])
        #expect(commit.author?.login == "octocat")
        #expect(commit.htmlURL != nil)
    }

    @Test("Commit without author falls back to committer, then stubs")
    func commitToleratesMissingSignatures() throws {
        // No author block; committer has a date but no name → email
        // tolerates absence, name falls back to the stub value.
        let json = """
        {
          "sha": "abc",
          "commit": {
            "message": "Liquid-only change",
            "committer": {"date": "2026-07-28T10:00:00Z"}
          },
          "parents": []
        }
        """

        let commit = try Self.decode(GitHubCommit.self, json)

        #expect(commit.authorName == "(unknown)")
        #expect(commit.authorEmail.isEmpty)
        #expect(commit.committerDate != nil)
        #expect(commit.author == nil)
        #expect(commit.parentSHAs.isEmpty)
    }

    @Test("Commit with both signatures missing uses epoch stubs")
    func commitWithNoSignatures() throws {
        let json = """
        {
          "sha": "def",
          "commit": {"message": "bare"},
          "parents": [{"sha": "root"}]
        }
        """

        let commit = try Self.decode(GitHubCommit.self, json)

        #expect(commit.authorName == "(unknown)")
        #expect(commit.committerName == "(unknown)")
        #expect(
            commit.authorDate == Date(timeIntervalSince1970: 0)
        )
        #expect(commit.parentSHAs == ["root"])
    }

    // MARK: - Tree

    @Test("Tree response decodes entries")
    func treeDecodes() throws {
        let json = """
        {
          "sha": "rootsha",
          "truncated": false,
          "tree": [
            {
              "sha": "tree1",
              "path": "Sources",
              "mode": "040000",
              "type": "tree",
              "size": 0
            },
            {
              "sha": "blob1",
              "path": "Sources/App.swift",
              "mode": "100644",
              "type": "blob",
              "size": 1234
            }
          ]
        }
        """

        let tree = try Self.decode(GitHubTreeResponse.self, json)

        #expect(tree.tree.count == 2)
        #expect(tree.tree[0].isDirectory)
        #expect(tree.tree[0].name == "Sources")
        #expect(tree.tree[1].isFile)
        #expect(tree.tree[1].size == 1234)
        #expect(tree.tree[1].sha == "blob1")
    }

    @Test("Tree entry without size is tolerated")
    func treeEntryWithoutSize() throws {
        let json = """
        {"sha": "t1", "path": "a/b", "mode": "040000", "type": "tree"}
        """

        let entry = try Self.decode(GitHubTreeEntry.self, json)

        #expect(entry.isDirectory)
        #expect(entry.size == nil)
        #expect(entry.name == "b")
    }

    // MARK: - Branches & tags

    @Test("Branch decodes nested commit object and defaults protection")
    func branchDecodes() throws {
        let json = """
        {
          "name": "main",
          "commit": {"sha": "abc123"},
          "protected": true
        }
        """
        let branch = try Self.decode(GitHubBranch.self, json)

        #expect(branch.name == "main")
        #expect(branch.commitSHA == "abc123")
        #expect(branch.isProtected)
    }

    @Test("Branch without protected flag and with raw sha commit")
    func branchToleratesMissingFields() throws {
        let json = """
        {"name": "feature/x", "commit": "abc123"}
        """
        let branch = try Self.decode(GitHubBranch.self, json)

        #expect(branch.commitSHA == "abc123")
        #expect(branch.isProtected == false)
    }

    @Test("Tag decodes nested commit sha")
    func tagDecodes() throws {
        let json = """
        {
          "name": "v1.0",
          "commit": {"sha": "abc123", "url": "https://…"}
        }
        """
        let tag = try Self.decode(GitHubTag.self, json)

        #expect(tag.name == "v1.0")
        #expect(tag.commitSHA == "abc123")
    }

    // MARK: - Contents

    @Test("Directory contents decode as file entries")
    func directoryContentsDecode() throws {
        let json = """
        [
          {
            "name": "Sources",
            "path": "Sources",
            "sha": "tree1",
            "size": 0,
            "type": "dir",
            "html_url": "https://github.com/o/r/tree/main/Sources"
          },
          {
            "name": "README.md",
            "path": "README.md",
            "sha": "blob1",
            "size": 100,
            "type": "file"
          }
        ]
        """

        let decoder = JSONDecoder()
        let entries = try decoder.decode(
            [GitHubContentEntry].self,
            from: Data(json.utf8)
        )

        #expect(entries.count == 2)
        #expect(entries[0].isDirectory)
        #expect(!entries[0].isFile)
        #expect(entries[0].mode == "")
        #expect(entries[0].htmlURL != nil)
        #expect(entries[1].isFile)
        #expect(entries[1].mode == "")
        #expect(entries[1].htmlURL == nil)
    }

    @Test("File content base64 with line breaks decodes to data")
    func fileContentDecodes() throws {
        // "hello git mobile" base64-encoded.
        let json = """
        {
          "content": "aGVsbG8gZ2l0IG1vYmlsZQ==\\n",
          "encoding": "base64"
        }
        """

        let content = try Self.decode(
            GitHubFileContent.self,
            json
        )

        #expect(content.data == Data("hello git mobile".utf8))
        #expect(content.isTooLarge == false)
    }

    @Test("Oversized file has null content")
    func oversizedFileIsTooLarge() throws {
        let json = """
        {"content": null, "encoding": "none"}
        """
        let content = try Self.decode(
            GitHubFileContent.self,
            json
        )

        #expect(content.isTooLarge)
        #expect(content.data == nil)
    }

    @Test("Non-base64 encoding yields nil data")
    func nonBase64EncodingYieldsNil() throws {
        let json = """
        {"content": "raw text", "encoding": "none"}
        """
        let content = try Self.decode(
            GitHubFileContent.self,
            json
        )

        #expect(content.encoding == "none")
        #expect(content.data == nil)
        #expect(content.isTooLarge == false)
    }
}
