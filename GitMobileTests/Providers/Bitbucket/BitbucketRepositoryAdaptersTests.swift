import Foundation
import Testing

@testable import GitMobile

/// Synthetic fixtures: every uuid, name, hash and URL is made up.
@Suite("Bitbucket repository and commit adapters")
struct BitbucketRepositoryAdaptersTests {
    private static let base =
        "https://api.bitbucket.org/2.0/repositories/team-a/alpha"
    private static let projectID = 7
    private static let hash = String(repeating: "a", count: 40)

    // MARK: - Endpoint builders

    @Test("Tree requests keep the trailing slash and encode each component")
    func treeURLs() throws {
        func url(_ request: BitbucketRESTRequest<
            BitbucketPage<BitbucketSourceEntry>
        >) throws -> String {
            try Self.makeClient(BitbucketRoutingTransport([:]))
                .urlRequest(for: request).url?.absoluteString ?? ""
        }

        #expect(
            try url(
                BitbucketRepositoryEndpoint.tree(
                    repositoryPath: "team-a/alpha",
                    revision: "main",
                    path: ""
                )
            ) == "\(Self.base)/src/main/?pagelen=100"
        )
        #expect(
            try url(
                BitbucketRepositoryEndpoint.tree(
                    repositoryPath: "team-a/alpha",
                    revision: "main",
                    path: "/docs/my folder/"
                )
            ) == "\(Self.base)/src/main/docs/my%20folder/?pagelen=100"
        )
    }

    @Test("File requests encode spaces, hash and question marks")
    func fileURLs() throws {
        let client = Self.makeClient(BitbucketRoutingTransport([:]))

        let meta = try client.urlRequest(
            for: BitbucketRepositoryEndpoint.fileMeta(
                repositoryPath: "team-a/alpha",
                revision: "main",
                path: "my dir/read me #1?.md"
            )
        )
        #expect(
            meta.url?.absoluteString
                == "\(Self.base)/src/main/my%20dir/read%20me%20%231%3F.md?format=meta"
        )

        let raw = try client.urlRequest(
            for: BitbucketRepositoryEndpoint.fileRaw(
                repositoryPath: "team-a/alpha",
                revision: "main",
                path: "my dir/a.txt"
            )
        )
        #expect(
            raw.url?.absoluteString
                == "\(Self.base)/src/main/my%20dir/a.txt"
        )
    }

    @Test("A branch with a slash is one revision in commits and branch URLs")
    func slashRefURLs() throws {
        let client = Self.makeClient(BitbucketRoutingTransport([:]))

        let commits = try client.urlRequest(
            for: BitbucketRepositoryEndpoint.commits(
                repositoryPath: "team-a/alpha",
                ref: "feature/x y",
                path: "a b/c.txt"
            )
        )
        #expect(
            commits.url?.absoluteString
                == "\(Self.base)/commits/feature/x%20y?pagelen=30&path=a%20b/c.txt"
        )

        let branch = try client.urlRequest(
            for: BitbucketRepositoryEndpoint.branch(
                repositoryPath: "team-a/alpha",
                name: "feature/x"
            )
        )
        #expect(
            branch.url?.absoluteString
                == "\(Self.base)/refs/branches/feature/x"
        )
        #expect(BitbucketRepositoryEndpoint.needsHashRevision("feature/x"))
        #expect(!BitbucketRepositoryEndpoint.needsHashRevision("main"))
    }

    @Test("A branch search is a quoted BBQL name filter")
    func branchSearchQuery() throws {
        let client = Self.makeClient(BitbucketRoutingTransport([:]))

        let request = try client.urlRequest(
            for: BitbucketRepositoryEndpoint.branches(
                repositoryPath: "team-a/alpha",
                search: #" fix"it "#
            )
        )

        let items = URLComponents(
            url: try #require(request.url),
            resolvingAgainstBaseURL: false
        )?.queryItems
        #expect(
            items?.first { $0.name == "q" }?.value
                == #"name ~ "fix\"it""#
        )
    }

    // MARK: - Tree

    @Test("The root and a nested directory load lazily, directories first")
    func treeRootAndNested() async throws {
        let transport = BitbucketRoutingTransport([
            "\(Self.base)/src/main/?pagelen=100": .json(
                Self.page([
                    Self.entryJSON("b.txt", type: "commit_file", size: 3),
                    Self.entryJSON("src", type: "commit_directory"),
                    Self.entryJSON("a.txt", type: "commit_file", size: 1),
                ])
            ),
            "\(Self.base)/src/main/src/?pagelen=100": .json(
                Self.page([
                    Self.entryJSON("src/main.swift", type: "commit_file", size: 9)
                ])
            ),
        ])
        let loader = Self.makeRepositoryLoader(transport)

        let root = try await loader.loadTreePage(
            projectID: Self.projectID,
            ref: "main",
            path: "",
            after: nil
        )
        #expect(root.items.map(\.name) == ["src", "a.txt", "b.txt"])
        #expect(root.items.map(\.isDirectory) == [true, false, false])
        #expect(transport.requestCount == 1)

        let nested = try await loader.loadTreePage(
            projectID: Self.projectID,
            ref: "main",
            path: "src",
            after: nil
        )
        #expect(nested.items.map(\.path) == ["src/main.swift"])
        #expect(nested.items.first?.name == "main.swift")
        #expect(nested.nextPageURL == nil)
    }

    @Test("Tree pagination follows next verbatim")
    func treePagination() async throws {
        let next = "\(Self.base)/src/main/?pagelen=100&page=ByUK"
        let transport = BitbucketRoutingTransport([
            "\(Self.base)/src/main/?pagelen=100": .json(
                Self.page(
                    [Self.entryJSON("a.txt", type: "commit_file", size: 1)],
                    next: next
                )
            ),
            next: .json(
                Self.page([
                    Self.entryJSON("z.txt", type: "commit_file", size: 1)
                ])
            ),
        ])
        let loader = Self.makeRepositoryLoader(transport)

        let first = try await loader.loadTreePage(
            projectID: Self.projectID,
            ref: "main",
            path: "",
            after: nil
        )
        let second = try await loader.loadTreePage(
            projectID: Self.projectID,
            ref: "main",
            path: "",
            after: first.nextPageURL
        )

        #expect(first.nextPageURL?.absoluteString == next)
        #expect(second.items.map(\.name) == ["z.txt"])
        #expect(second.nextPageURL == nil)
    }

    @Test("A ref with a slash is replaced by its commit hash for src")
    func treeResolvesSlashRef() async throws {
        let transport = BitbucketRoutingTransport([
            "\(Self.base)/commits/feature/x?pagelen=1": .json(
                Self.page([Self.commitJSON(hash: Self.hash)])
            ),
            "\(Self.base)/src/\(Self.hash)/?pagelen=100": .json(
                Self.page([
                    Self.entryJSON("a.txt", type: "commit_file", size: 1)
                ])
            ),
        ])
        let loader = Self.makeRepositoryLoader(transport)

        let page = try await loader.loadTreePage(
            projectID: Self.projectID,
            ref: "feature/x",
            path: "",
            after: nil
        )

        #expect(page.items.map(\.name) == ["a.txt"])
        #expect(transport.requestCount == 2)
    }

    @Test("A project the resolver does not know is not found, with no request")
    func unknownProject() async throws {
        let transport = BitbucketRoutingTransport([:])
        let loader = Self.makeRepositoryLoader(transport)

        await #expect(throws: ProviderError.api(.notFound)) {
            try await loader.loadTreePage(
                projectID: 999,
                ref: "main",
                path: "",
                after: nil
            )
        }
        #expect(transport.requestCount == 0)
    }

    // MARK: - File

    @Test("A text file is probed with format=meta, then fetched raw")
    func textFile() async throws {
        let transport = BitbucketRoutingTransport([
            "\(Self.base)/src/main/dir/a%20b.txt?format=meta": .json(
                Self.entryJSON(
                    "dir/a b.txt",
                    type: "commit_file",
                    size: 12
                )
            ),
            "\(Self.base)/src/main/dir/a%20b.txt": .json("hello\nworld\n"),
        ])
        let loader = Self.makeRepositoryLoader(transport)

        let document = try await loader.loadSource(
            at: Self.route(path: "dir/a b.txt")
        )

        #expect(document.source == "hello\nworld\n")
        #expect(
            transport.requestedURLs == [
                "\(Self.base)/src/main/dir/a%20b.txt?format=meta",
                "\(Self.base)/src/main/dir/a%20b.txt",
            ]
        )
    }

    @Test("LFS and binary files are rejected before the raw download")
    func lfsAndBinaryAreNotDownloaded() async throws {
        for attribute in ["lfs", "binary"] {
            let transport = BitbucketRoutingTransport([
                "\(Self.base)/src/main/a.bin?format=meta": .json(
                    Self.entryJSON(
                        "a.bin",
                        type: "commit_file",
                        size: 128,
                        attributes: [attribute]
                    )
                )
            ])
            let loader = Self.makeRepositoryLoader(transport)

            await #expect(throws: RepositorySourceLoadError.binary) {
                try await loader.loadSource(
                    at: Self.route(path: "a.bin")
                )
            }
            #expect(transport.requestCount == 1)
        }
    }

    @Test("A file over the 10 MB limit is rejected before the raw download")
    func oversizedFileIsNotDownloaded() async throws {
        let transport = BitbucketRoutingTransport([
            "\(Self.base)/src/main/big.txt?format=meta": .json(
                Self.entryJSON(
                    "big.txt",
                    type: "commit_file",
                    size: 10 * 1_024 * 1_024 + 1
                )
            )
        ])
        let loader = Self.makeRepositoryLoader(transport)

        await #expect(throws: RepositorySourceLoadError.tooLarge) {
            try await loader.loadSource(at: Self.route(path: "big.txt"))
        }
        #expect(transport.requestCount == 1)
    }

    @Test("Metadata gate: size limit, attributes and media types")
    func metadataGate() throws {
        func meta(
            size: Int? = nil,
            attributes: [String] = [],
            mimetype: String? = nil
        ) throws -> BitbucketSourceEntry {
            try JSONDecoder().decode(
                BitbucketSourceEntry.self,
                from: Data(
                    Self.entryJSON(
                        "f",
                        type: "commit_file",
                        size: size,
                        attributes: attributes,
                        mimetype: mimetype
                    ).utf8
                )
            )
        }
        typealias Loader = BitbucketRepositoryLoaderAdapter<
            BitbucketRoutingTransport
        >

        #expect(Loader.rejection(for: try meta(size: 10)) == nil)
        #expect(
            Loader.rejection(
                for: try meta(size: Loader.maximumFileByteCount)
            ) == nil
        )
        #expect(
            Loader.rejection(
                for: try meta(size: Loader.maximumFileByteCount + 1)
            ) == .tooLarge
        )
        #expect(
            Loader.rejection(for: try meta(attributes: ["lfs"]))
                == .binary
        )
        #expect(
            Loader.rejection(for: try meta(mimetype: "image/png"))
                == .binary
        )
        #expect(
            Loader.rejection(for: try meta(mimetype: "image/svg+xml"))
                == nil
        )
        #expect(
            Loader.rejection(for: try meta(attributes: ["executable"]))
                == nil
        )
    }

    // MARK: - Commits

    @Test("History is pinned to the branch; author comes from user or raw")
    func commitsOfBranch() async throws {
        let transport = BitbucketRoutingTransport([
            "\(Self.base)/commits/main?pagelen=30": .json(
                Self.page([
                    Self.commitJSON(
                        hash: Self.hash,
                        date: "2026-12-02T14:57:22+00:00",
                        message: "Add feature\n\nLong body",
                        raw: "Raw Name <raw@example.invalid>",
                        displayName: "Linked Person"
                    ),
                    Self.commitJSON(
                        hash: String(repeating: "b", count: 40),
                        date: "2026-12-01T10:00:00+00:00",
                        message: "Unlinked",
                        raw: "Ghost Writer <ghost@example.invalid>",
                        displayName: nil
                    ),
                ])
            )
        ])
        let loader = Self.makeCommitLoader(transport)

        let page = try await loader.loadCommitsPage(
            projectID: Self.projectID,
            refName: "main",
            path: nil,
            all: false,
            after: nil
        )

        #expect(page.items.map(\.authorName) == ["Linked Person", "Ghost Writer"])
        #expect(
            page.items.map(\.authorEmail) == [
                "raw@example.invalid", "ghost@example.invalid",
            ]
        )
        #expect(page.items[0].title == "Add feature")
        #expect(page.items[0].message == "Add feature\n\nLong body")
        #expect(page.items[0].shortID == "aaaaaaaa")
        #expect(
            page.items[0].authoredDate
                == Date(timeIntervalSince1970: 1_796_223_442)
        )
        #expect(
            page.items[0].webURL?.absoluteString
                == "https://bitbucket.org/team-a/alpha/commits/\(Self.hash)"
        )
    }

    @Test("Without a branch the default branch is used, never all branches")
    func commitsDefaultBranch() async throws {
        let transport = BitbucketRoutingTransport([
            Self.base: .json(Self.repositoryJSON(mainBranch: "trunk")),
            "\(Self.base)/commits/trunk?pagelen=30": .json(
                Self.page([Self.commitJSON(hash: Self.hash)])
            ),
        ])
        let loader = Self.makeCommitLoader(transport)

        let page = try await loader.loadCommitsPage(
            projectID: Self.projectID,
            refName: nil,
            path: nil,
            all: false,
            after: nil
        )

        #expect(page.items.count == 1)
        #expect(
            transport.requestedURLs.last
                == "\(Self.base)/commits/trunk?pagelen=30"
        )
    }

    @Test("A file path filters the history of its branch and follows next")
    func fileHistoryAndPagination() async throws {
        let next = "\(Self.base)/commits/main?pagelen=30&page=2"
        let transport = BitbucketRoutingTransport([
            "\(Self.base)/commits/main?pagelen=30&path=docs/a%20b.md": .json(
                Self.page([Self.commitJSON(hash: Self.hash)], next: next)
            ),
            next: .json(
                Self.page([
                    Self.commitJSON(hash: String(repeating: "c", count: 40))
                ])
            ),
        ])
        let loader = Self.makeCommitLoader(transport)

        let first = try await loader.loadCommitsPage(
            projectID: Self.projectID,
            refName: "main",
            path: "docs/a b.md",
            all: false,
            after: nil
        )
        let second = try await loader.loadCommitsPage(
            projectID: Self.projectID,
            refName: "main",
            path: "docs/a b.md",
            all: false,
            after: first.nextPageURL
        )

        #expect(first.nextPageURL?.absoluteString == next)
        #expect(second.items.count == 1)
        #expect(second.nextPageURL == nil)
    }

    @Test("An author without a linked user is parsed from author.raw")
    func authorParsing() {
        #expect(
            BitbucketCommit.parseAuthor(raw: "Jane Roe <jane@example.invalid>")
                == (name: "Jane Roe", email: "jane@example.invalid")
        )
        #expect(
            BitbucketCommit.parseAuthor(raw: "<only@example.invalid>")
                == (name: "only@example.invalid", email: "only@example.invalid")
        )
        #expect(
            BitbucketCommit.parseAuthor(raw: "Just A Name")
                == (name: "Just A Name", email: nil)
        )
        #expect(
            BitbucketCommit.parseAuthor(raw: "  ")
                == (name: nil, email: nil)
        )
    }

    @Test("Commit diffs stay unavailable until their own vertical")
    func commitDiffUnavailable() async throws {
        let transport = BitbucketRoutingTransport([:])
        let loader = Self.makeCommitLoader(transport)

        await #expect(throws: ProviderError.api(.notFound)) {
            try await loader.loadCommitDiff(
                at: CommitDiffRoute(
                    projectID: Self.projectID,
                    commitSHA: Self.hash
                )
            )
        }
        #expect(transport.requestCount == 0)
    }

    // MARK: - Branches and tags

    @Test("The default branch is marked from mainbranch; nothing is protected")
    func branches() async throws {
        let transport = BitbucketRoutingTransport([
            Self.base: .json(Self.repositoryJSON(mainBranch: "main")),
            "\(Self.base)/refs/branches?pagelen=100": .json(
                Self.page([
                    Self.branchJSON("feature/x"),
                    Self.branchJSON("main"),
                ])
            ),
        ])
        let loader = Self.makeRepositoryLoader(transport)

        let page = try await loader.loadBranchesPage(
            projectID: Self.projectID,
            search: nil,
            after: nil
        )

        #expect(page.items.map(\.name) == ["feature/x", "main"])
        #expect(page.items.map(\.isDefault) == [false, true])
        #expect(page.items.map(\.isProtected) == [false, false])
        #expect(
            page.items.first?.webURL?.absoluteString
                == "https://bitbucket.org/team-a/alpha/branch/feature/x"
        )
    }

    @Test("The default branch is looked up once per repository")
    func defaultBranchIsCached() async throws {
        let transport = BitbucketRoutingTransport([
            Self.base: .json(Self.repositoryJSON(mainBranch: "main")),
            "\(Self.base)/refs/branches?pagelen=100": .json(
                Self.page([Self.branchJSON("main")])
            ),
            "\(Self.base)/refs/branches/main": .json(Self.branchJSON("main")),
        ])
        let loader = Self.makeRepositoryLoader(transport)

        _ = try await loader.loadBranchesPage(
            projectID: Self.projectID,
            search: nil,
            after: nil
        )
        let branch = try await loader.loadBranch(
            projectID: Self.projectID,
            name: "main"
        )

        #expect(branch.isDefault)
        #expect(
            transport.requestedURLs.filter { $0 == Self.base }.count == 1
        )
    }

    @Test("Tags carry their message and date")
    func tags() async throws {
        let transport = BitbucketRoutingTransport([
            "\(Self.base)/refs/tags?pagelen=100": .json(
                Self.page([
                    """
                    {"name":"v1.0","message":"First release",
                     "date":"2026-11-25T13:39:29+00:00",
                     "target":{"hash":"\(Self.hash)"}}
                    """,
                    #"{"name":"light","target":{"hash":"\#(Self.hash)"}}"#,
                ])
            )
        ])
        let loader = Self.makeRepositoryLoader(transport)

        let page = try await loader.loadTagsPage(
            projectID: Self.projectID,
            after: nil
        )

        #expect(page.items.map(\.name) == ["v1.0", "light"])
        #expect(page.items[0].message == "First release")
        #expect(
            page.items[0].commitDate
                == Date(timeIntervalSince1970: 1_795_613_969)
        )
        #expect(page.items[0].commitID == Self.hash)
        #expect(page.items[1].message == nil)
        #expect(page.items[1].commitDate == nil)
    }

    @Test("Branch and tag counters come from the size of a one-item page")
    func overviewCounts() async throws {
        let transport = BitbucketRoutingTransport([
            "\(Self.base)/refs/branches?pagelen=1": .json(
                #"{"pagelen":1,"size":4,"values":[\#(Self.branchJSON("main"))]}"#
            ),
            "\(Self.base)/refs/tags?pagelen=1": .json(
                #"{"pagelen":1,"size":0,"values":[]}"#
            ),
        ])
        let loader = BitbucketProjectOverviewLoaderAdapter(
            client: Self.makeClient(transport),
            resolver: Self.makeResolver()
        )

        #expect(try await loader.loadBranchCount(projectID: Self.projectID) == 4)
        #expect(try await loader.loadTagCount(projectID: Self.projectID) == 0)
        #expect(
            try await loader.loadOpenMergeRequestCount(
                projectID: Self.projectID
            ) == nil
        )
        #expect(
            try await loader.loadLanguages(projectID: Self.projectID).isEmpty
        )
        #expect(transport.requestCount == 2)
    }

    @Test("Blame, search and file deletion send no request")
    func unsupportedRepositoryCalls() async throws {
        let transport = BitbucketRoutingTransport([:])
        let loader = Self.makeRepositoryLoader(transport)

        await #expect(throws: ProviderError.api(.notFound)) {
            try await loader.loadBlame(
                projectID: Self.projectID,
                ref: "main",
                path: "a.txt"
            )
        }
        await #expect(throws: ProviderError.api(.notFound)) {
            try await loader.loadSearchPage(
                projectID: Self.projectID,
                ref: "main",
                query: "x",
                after: nil
            )
        }
        await #expect(throws: ProviderError.api(.forbidden)) {
            try await loader.deleteFile(
                projectID: Self.projectID,
                ref: "main",
                path: "a.txt",
                commitMessage: "x"
            )
        }
        #expect(transport.requestCount == 0)
    }

    // MARK: - Helpers

    private static func makeClient(
        _ transport: BitbucketRoutingTransport
    ) -> BitbucketRESTClient<BitbucketRoutingTransport> {
        BitbucketRESTClient(
            authorization: BitbucketAuthorization(token: "bb-test"),
            transport: transport
        )
    }

    private static func makeResolver() -> BitbucketRepositoryPathResolver {
        let resolver = BitbucketRepositoryPathResolver()
        resolver.remember(projectID: projectID, fullPath: "team-a/alpha")
        return resolver
    }

    private static func makeRepositoryLoader(
        _ transport: BitbucketRoutingTransport
    ) -> BitbucketRepositoryLoaderAdapter<BitbucketRoutingTransport> {
        BitbucketRepositoryLoaderAdapter(
            client: makeClient(transport),
            resolver: makeResolver(),
            defaultBranches: BitbucketDefaultBranchCache()
        )
    }

    private static func makeCommitLoader(
        _ transport: BitbucketRoutingTransport
    ) -> BitbucketCommitLoaderAdapter<BitbucketRoutingTransport> {
        BitbucketCommitLoaderAdapter(
            client: makeClient(transport),
            resolver: makeResolver(),
            defaultBranches: BitbucketDefaultBranchCache()
        )
    }

    private static func route(path: String) -> RepositoryFileRoute {
        RepositoryFileRoute(
            projectID: projectID,
            projectWebURL: URL(string: "https://bitbucket.org/team-a/alpha"),
            ref: "main",
            path: path,
            blobID: nil
        )
    }

    private static func page(
        _ values: [String],
        next: String? = nil
    ) -> String {
        let nextField = next.map { #","next":"\#($0)""# } ?? ""
        return #"{"pagelen":100,"values":[\#(values.joined(separator: ","))]\#(nextField)}"#
    }

    private static func entryJSON(
        _ path: String,
        type: String,
        size: Int? = nil,
        attributes: [String] = [],
        mimetype: String? = nil
    ) -> String {
        let attributeList = attributes.map { "\"\($0)\"" }
            .joined(separator: ",")
        let sizeField = size.map { #","size":\#($0)"# } ?? ""
        let mimeField = mimetype.map { #","mimetype":"\#($0)""# } ?? ""
        return #"{"type":"\#(type)","path":"\#(path)","attributes":[\#(attributeList)]\#(sizeField)\#(mimeField)}"#
    }

    private static func commitJSON(
        hash: String,
        date: String = "2026-12-02T14:57:22+00:00",
        message: String = "Message",
        raw: String = "Some One <one@example.invalid>",
        displayName: String? = nil
    ) -> String {
        let user = displayName.map {
            #","user":{"uuid":"{u-1}","display_name":"\#($0)"}"#
        } ?? ""
        let escapedMessage = message.replacingOccurrences(of: "\n", with: "\\n")
        return """
            {"hash":"\(hash)","date":"\(date)","message":"\(escapedMessage)",
             "author":{"raw":"\(raw)"\(user)},
             "parents":[],
             "links":{"html":{"href":"https://bitbucket.org/team-a/alpha/commits/\(hash)"}}}
            """
    }

    private static func branchJSON(_ name: String) -> String {
        #"{"name":"\#(name)","target":{"hash":"\#(hash)","date":"2026-12-02T14:57:22+00:00"}}"#
    }

    private static func repositoryJSON(mainBranch: String?) -> String {
        let main = mainBranch.map {
            #","mainbranch":{"type":"branch","name":"\#($0)"}"#
        } ?? ""
        return """
            {"uuid":"{r-1}","slug":"alpha","full_name":"team-a/alpha",
             "name":"Alpha","is_private":true\(main)}
            """
    }
}
