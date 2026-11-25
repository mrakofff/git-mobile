import Foundation
import Testing
@testable import GitMobile

@Suite("GitLab repository endpoints")
struct GitLabRepositoryEndpointTests {
    @Test("Builds root and nested tree requests")
    func buildsTreeRequests() throws {
        let root = try requestURL(
            GitLabRepositoryEndpoints.tree(
                projectID: 42,
                ref: "main",
                path: ""
            )
        )
        let nested = try requestURL(
            GitLabRepositoryEndpoints.tree(
                projectID: 42,
                ref: "feature/source viewer",
                path: "Sources/App UI"
            )
        )

        #expect(
            root.absoluteString
                == "https://gitlab.example.com/api/v4/"
                + "projects/42/repository/tree"
                + "?ref=main&per_page=100"
        )
        #expect(
            nested.absoluteString
                == "https://gitlab.example.com/api/v4/"
                + "projects/42/repository/tree"
                + "?path=Sources/App%20UI"
                + "&ref=feature/source%20viewer"
                + "&per_page=100"
        )
    }

    @Test("Builds branch and repository search requests")
    func buildsBranchAndSearchRequests() throws {
        let branches = try requestURL(
            GitLabRepositoryEndpoints.branches(
                projectID: 42,
                search: "release"
            )
        )
        let branch = try requestURL(
            GitLabRepositoryEndpoints.branch(
                projectID: 42,
                name: "release/1.0"
            )
        )
        let search = try requestURL(
            GitLabRepositoryEndpoints.search(
                projectID: 42,
                ref: "main",
                query: "SourceView"
            )
        )

        #expect(
            branches.absoluteString
                == "https://gitlab.example.com/api/v4/"
                + "projects/42/repository/branches"
                + "?search=release&per_page=100"
        )
        #expect(
            branch.absoluteString
                == "https://gitlab.example.com/api/v4/"
                + "projects/42/repository/branches/"
                + "release%2F1.0"
        )
        #expect(
            search.absoluteString
                == "https://gitlab.example.com/api/v4/"
                + "projects/42/search"
                + "?scope=blobs&search=SourceView"
                + "&ref=main&per_page=20"
        )
    }

    @Test("Builds blame and delete-file requests")
    func buildsBlameAndDeleteFileRequests() throws {
        let blame = try requestURL(
            GitLabRepositoryEndpoints.blame(
                projectID: 42,
                ref: "main",
                path: "Sources/App.swift"
            )
        )
        let delete = GitLabRepositoryEndpoints.deleteFile(
            projectID: 42,
            ref: "main",
            path: "Sources/App.swift",
            commitMessage: "Delete App.swift"
        )
        let deleteURL = try requestURL(delete)

        #expect(blame.absoluteString
            == "https://gitlab.example.com/api/v4/"
                + "projects/42/repository/blame"
                + "?filepath=Sources/App.swift&ref=main")
        #expect(deleteURL.absoluteString
            == "https://gitlab.example.com/api/v4/"
                + "projects/42/repository/files/"
                + "Sources%2FApp.swift"
                + "?ref=main&commit_message=Delete%20App.swift")
        #expect(delete.requiredAccess == .write)
    }

    @Test("Encodes a file path as one raw endpoint component")
    func buildsRawFileRequest() throws {
        let route = GitLabRepositoryFileRoute(
            projectID: 42,
            projectWebURL: nil,
            ref: "feature/source viewer",
            path: "Sources/App UI/File.swift",
            blobID: "blob-sha"
        )
        let request = try GitLabRequestBuilder(
            host: GitLabHost(
                "gitlab.example.com"
            ),
            authorization:
                .personalAccessToken(
                    "pat-secret"
                )
        )
        .build(
            GitLabRepositoryEndpoints
                .rawFile(at: route)
        )

        #expect(
            request.url?.absoluteString
                == "https://gitlab.example.com/api/v4/"
                + "projects/42/repository/files/"
                + "Sources%2FApp%20UI%2FFile.swift/raw"
                + "?ref=feature/source%20viewer"
        )
        #expect(
            request.value(
                forHTTPHeaderField: "Accept"
            )
                == "text/plain, application/octet-stream, */*"
        )
    }
}

@Suite("GitLab repository tag decoding")
struct GitLabRepositoryTagDecodingTests {
    @Test("Decodes the nested commit date of a tag")
    func decodesCommitDate() throws {
        let json = """
        [
            {
                "name": "v1.2.0",
                "message": "",
                "target": "f8c6c6",
                "commit": {
                    "id": "f8c6c6",
                    "created_at": "2025-05-22T12:41:13.000+00:00"
                },
                "created_at": null
            },
            {
                "name": "annotated",
                "message": "annotation text",
                "target": "aa11bb22",
                "commit": {
                    "id": "aa11bb22",
                    "created_at": "2024-01-02T03:04:05.000+00:00"
                },
                "created_at": "2024-01-02T03:04:05.000+00:00"
            }
        ]
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let tags = try decoder.decode(
            [GitLabRepositoryTag].self,
            from: Data(json.utf8)
        )
        let expected = ISO8601DateFormatter()
        expected.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        #expect(
            tags[0].commitDate
                == expected.date(from: "2025-05-22T12:41:13.000Z")
        )
        #expect(tags[0].commitID == "f8c6c6")
        #expect(
            tags[1].commitDate
                == expected.date(from: "2024-01-02T03:04:05.000Z")
        )
    }
}

private extension GitLabRepositoryEndpointTests {
    nonisolated func requestURL<Response>(
        _ endpoint: GitLabAPIRequest<Response>
    ) throws -> URL {
        let request = try GitLabRequestBuilder(
            host: GitLabHost(
                "gitlab.example.com"
            ),
            authorization:
                .personalAccessToken(
                    "pat-secret"
                )
        )
        .build(endpoint)

        return try #require(request.url)
    }
}
