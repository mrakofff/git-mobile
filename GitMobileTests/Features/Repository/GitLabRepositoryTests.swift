import Foundation
import Testing
@testable import GitMobile

@Suite("GitLab repository contract")
struct GitLabRepositoryTests {
    @Test("Decodes tree entry kinds without losing unknown values")
    func decodesTreeEntries() throws {
        let data = Data(
            """
            [
              {
                "id": "tree-sha",
                "name": "Sources",
                "type": "tree",
                "path": "Sources",
                "mode": "040000"
              },
              {
                "id": "blob-sha",
                "name": "App.swift",
                "type": "blob",
                "path": "Sources/App.swift",
                "mode": "100644"
              },
              {
                "id": "future-sha",
                "name": "Future",
                "type": "future_kind",
                "path": "Future",
                "mode": "000000"
              }
            ]
            """.utf8
        )

        let entries = try JSONDecoder()
            .decode(
                [RepositoryEntry].self,
                from: data
            )

        #expect(entries[0].isDirectory)
        #expect(entries[1].isFile)
        #expect(
            entries[2].type
                == .unknown("future_kind")
        )
    }

    @Test("Decodes branch and search presentation fields")
    func decodesBranchAndSearchResult() throws {
        let branch = try JSONDecoder()
            .decode(
                RepositoryBranch.self,
                from: Data(
                    """
                    {
                      "name": "main",
                      "default": true,
                      "protected": true,
                      "web_url": "https://gitlab.example.com/group/app/-/tree/main"
                    }
                    """.utf8
                )
            )
        let result = try JSONDecoder()
            .decode(
                GitLabRepositorySearchResult.self,
                from: Data(
                    """
                    {
                      "id": null,
                      "path": "Sources/App.swift",
                      "filename": "App.swift",
                      "ref": "main",
                      "startline": 12,
                      "project_id": 42
                    }
                    """.utf8
                )
            )

        #expect(branch.isDefault)
        #expect(branch.isProtected)
        #expect(branch.safeWebURL?.scheme == "https")
        #expect(result.displayName == "App.swift")
        #expect(result.parentPath == "Sources")
        #expect(result.startLine == 12)
    }

    @Test("Sorts folders before files and submodules")
    @MainActor
    func sortsRepositoryEntries() {
        let model = RepositoryDirectoryModel(
            loadPage: { _ in
                GitLabResourcePage(
                    items: [],
                    nextPageURL: nil
                )
            },
            identity: \RepositoryEntry.id,
            searchValues: { [$0.name] }
        )
        _ = model.reconcileItem(
            entry(
                id: "b",
                name: "z.swift",
                type: .blob
            )
        )
        _ = model.reconcileItem(
            entry(
                id: "c",
                name: "Vendor",
                type: .commit
            )
        )
        _ = model.reconcileItem(
            entry(
                id: "a",
                name: "Sources",
                type: .tree
            )
        )

        #expect(
            model.sortedRepositoryEntries
                .map(\.name)
                == [
                    "Sources",
                    "z.swift",
                    "Vendor",
                ]
        )
    }

    @Test("Pins the default branch before alphabetized branches")
    @MainActor
    func sortsRepositoryBranches() {
        let model = RepositoryBranchesModel(
            loadPage: { _ in
                GitLabResourcePage(
                    items: [],
                    nextPageURL: nil
                )
            },
            identity: \RepositoryBranch.name,
            searchValues: { [$0.name] }
        )
        _ = model.reconcileItem(
            branch(name: "release/2.0")
        )
        _ = model.reconcileItem(
            branch(name: "main", isDefault: true)
        )
        _ = model.reconcileItem(
            branch(name: "develop")
        )

        #expect(
            model.sortedRepositoryBranches
                .map(\.name)
                == [
                    "main",
                    "develop",
                    "release/2.0",
                ]
        )
    }

    @Test("Loads a paginated default branch into the first page")
    @MainActor
    func loadsPaginatedDefaultBranchFirst() async {
        let firstPage = (0..<100).map {
            branch(
                name: String(
                    format: "branch-%03d",
                    $0
                )
            )
        }
        let loader = RepositoryBranchLoaderStub(
            firstPage: firstPage,
            defaultBranch: branch(
                name: "z-main",
                isDefault: true
            )
        )
        let model = RepositoryBranchesModel(
            projectID: 42,
            defaultBranchName: "z-main",
            loader: loader
        )

        await model.loadIfNeeded()

        #expect(model.items.first?.name == "z-main")
        #expect(
            model.sortedRepositoryBranches.first?.name
                == "z-main"
        )
        #expect(model.items.count == 101)
    }

    @Test("Decodes blame ranges with their commit and lines")
    func decodesBlameRanges() throws {
        let data = Data(
            """
            [
              {
                "commit": {
                  "id": "c856e4e1a1b2c3d4e5f60718293a4b5c6d7e8f90",
                  "short_id": "c856e4e1",
                  "title": "Add blame layout",
                  "author_name": "Andrei Mrakoff",
                  "author_email": "andrei@example.com",
                  "authored_date": "2026-11-01T10:00:00Z",
                  "committer_name": "Andrei Mrakoff",
                  "committer_email": "andrei@example.com",
                  "committed_date": "2026-11-01T10:00:00Z",
                  "message": "Add blame layout",
                  "parent_ids": []
                },
                "lines": [
                  "import Foundation",
                  "struct Example {}"
                ]
              }
            ]
            """.utf8
        )

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let ranges = try decoder.decode(
            [BlameRange].self,
            from: data
        )

        #expect(ranges.count == 1)
        #expect(
            ranges[0].commit.shortID == "c856e4e1"
        )
        #expect(
            ranges[0].commit.authorName == "Andrei Mrakoff"
        )
        #expect(ranges[0].lines.count == 2)
        #expect(ranges[0].lines[1] == "struct Example {}")
    }

    @Test("Builds a repository route from the project README URL")
    func buildsReadmeRoute() throws {
        let route = try #require(
            RepositoryFileRoute(
                readmeIn: makeTestProject(
                    readmeURL: URL(
                        string:
                            "https://gitlab.example.com/mobile/glab-ios/-/blob/feature/docs/Documentation/README.markdown"
                    ),
                    defaultBranch: "feature/docs"
                )
            )
        )

        #expect(route.projectID == 42)
        #expect(route.ref == "feature/docs")
        #expect(
            route.path
                == "Documentation/README.markdown"
        )
        #expect(route.fileName == "README.markdown")
        #expect(
            route.safeWebURL?.absoluteString
                == "https://gitlab.example.com/mobile/glab-ios/-/blob/feature/docs/Documentation/README.markdown"
        )
    }

    @Test(
        "Rejects untrusted or ambiguous project README URLs",
        arguments: [
            "https://attacker.example/mobile/glab-ios/-/blob/main/README.md",
            "https://gitlab.example.com/mobile/other/-/blob/main/README.md",
            "https://gitlab.example.com/mobile/glab-ios/-/blob/develop/README.md",
        ]
    )
    func rejectsUnsafeReadmeURL(
        readmeURL: String
    ) {
        let route = RepositoryFileRoute(
            readmeIn: makeTestProject(
                readmeURL: URL(
                    string: readmeURL
                )
            )
        )

        #expect(route == nil)
    }

    @Test("Only renders bounded Markdown files")
    func boundsRenderedMarkdown() {
        let markdown = GitLabSourceDocument(
            source: "# README",
            fileName: "README.MD"
        )
        let source = GitLabSourceDocument(
            source: "# README",
            fileName: "README.txt"
        )
        let oversized = GitLabSourceDocument(
            source: String(
                repeating: "a",
                count:
                    RepositoryFilePresentation
                    .maximumRenderedMarkdownByteCount
                    + 1
            ),
            fileName: "README.md"
        )

        #expect(
            RepositoryFilePresentation
                .supportsRenderedMarkdown(markdown)
        )
        #expect(
            !RepositoryFilePresentation
                .supportsRenderedMarkdown(source)
        )
        #expect(
            !RepositoryFilePresentation
                .supportsRenderedMarkdown(oversized)
        )
    }

    private nonisolated func entry(
        id: String,
        name: String,
        type: RepositoryEntryType
    ) -> RepositoryEntry {
        RepositoryEntry(
            id: id,
            name: name,
            type: type,
            path: name,
            mode: "100644"
        )
    }

    private nonisolated func branch(
        name: String,
        isDefault: Bool = false
    ) -> RepositoryBranch {
        RepositoryBranch(
            name: name,
            isDefault: isDefault,
            isProtected: false,
            webURL: nil
        )
    }
}

private nonisolated struct RepositoryBranchLoaderStub:
    RepositoryBrowsing
{
    let firstPage: [RepositoryBranch]
    let defaultBranch: RepositoryBranch

    func loadTreePage(
        projectID: Int,
        ref: String,
        path: String,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<RepositoryEntry>
    {
        throw .api(.notFound)
    }

    func loadBranchesPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<RepositoryBranch>
    {
        GitLabResourcePage<RepositoryBranch>(
            items: firstPage,
            nextPageURL: URL(
                string:
                    "https://gitlab.example.com/api/v4/"
                    + "projects/42/repository/branches?page=2"
            )
        )
    }

    func loadBranch(
        projectID: Int,
        name: String
    ) async throws(GitLabSessionClientError)
        -> RepositoryBranch
    {
        guard
            projectID == 42,
            name == defaultBranch.name
        else {
            throw .api(.notFound)
        }
        return defaultBranch
    }

    func loadTagsPage(
        projectID: Int,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<RepositoryTag>
    {
        throw .api(.notFound)
    }

    func loadSearchPage(
        projectID: Int,
        ref: String,
        query: String,
        after nextPageURL: URL?
    ) async throws(GitLabSessionClientError)
        -> GitLabResourcePage<RepositorySearchResult>
    {
        throw .api(.notFound)
    }

    func loadBlame(
        projectID: Int,
        ref: String,
        path: String
    ) async throws(GitLabSessionClientError)
        -> [BlameRange]
    {
        throw .api(.notFound)
    }
}
