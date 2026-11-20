import Foundation

/// GitHub REST v3 contents entry (`contents/{path}`). The endpoint
/// returns either an array (directory listing) or a single object
/// (file/symlink/submodule) — both decode to this shape.
nonisolated struct GitHubContentEntry:
    Decodable,
    Equatable,
    Sendable
{
    let name: String
    let path: String
    let sha: String
    let size: Int
    let type: String
    /// Git file mode (`100644` etc.). GitHub omits it on some
    /// entry shapes; the neutral `RepositoryEntry` expects a value.
    let mode: String
    let isFile: Bool
    let htmlURL: URL?

    private enum CodingKeys: String, CodingKey {
        case name
        case path
        case sha
        case size
        case type
        case mode
        case htmlURL = "html_url"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        name = try container.decode(String.self, forKey: .name)
        path = try container.decode(String.self, forKey: .path)
        sha = try container.decode(String.self, forKey: .sha)
        size = try container.decodeIfPresent(
            Int.self,
            forKey: .size
        ) ?? 0
        mode = try container.decodeIfPresent(
            String.self,
            forKey: .mode
        ) ?? ""
        let type = try container.decode(
            String.self,
            forKey: .type
        )
        self.type = type
        // "file" covers blobs; "symlink"/"submodule" also render as
        // documents in the spike.
        isFile = type != "dir"
        htmlURL = try container.decodeIfPresent(
            URL.self,
            forKey: .htmlURL
        )
    }

    var isDirectory: Bool {
        type == "dir"
    }

    var isSubmodule: Bool {
        type == "submodule"
    }
}

/// Base64 content of a single file blob from the contents endpoint.
/// GitHub wraps the text in `\n` every 60 characters.
nonisolated struct GitHubFileContent:
    Decodable,
    Equatable,
    Sendable
{
    private enum CodingKeys: String, CodingKey {
        case base64Content = "content"
        case encoding
    }

    let encoding: String?
    private let base64Content: String?

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        encoding = try container.decodeIfPresent(
            String.self,
            forKey: .encoding
        )

        // The API returns null content for files over 1 MB; those must
        // be re-fetched via the blob endpoint. Tolerate absence.
        base64Content = try container.decodeIfPresent(
            String.self,
            forKey: .base64Content
        )
    }

    var isTooLarge: Bool {
        base64Content == nil
    }

    /// Decoded UTF-8 bytes of the file, or nil when the content is
    /// omitted / uses a non-base64 encoding.
    var data: Data? {
        guard
            encoding == "base64",
            let base64Content
        else {
            return nil
        }

        return Data(
            base64Encoded: base64Content.replacingOccurrences(
                of: "\n",
                with: ""
            ),
            options: .ignoreUnknownCharacters
        )
    }
}
