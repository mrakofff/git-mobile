import Foundation

/// Provider-neutral project taxonomy shared by the wire DTOs and
/// the neutral view-facing `Project`. Decodes the GitLab REST v4
/// spelling of these fields.
nonisolated enum ProjectVisibility:
    Decodable,
    Equatable,
    Sendable
{
    case privateAccess
    case internalAccess
    case publicAccess
    case unknown(String)

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        self = switch value {
        case "private":
            .privateAccess
        case "internal":
            .internalAccess
        case "public":
            .publicAccess
        default:
            .unknown(value)
        }
    }

    var title: String {
        switch self {
        case .privateAccess:
            "Private"
        case .internalAccess:
            "Internal"
        case .publicAccess:
            "Public"
        case let .unknown(value):
            value.isEmpty ? "Unknown" : value.capitalized
        }
    }

    var systemImage: String {
        switch self {
        case .privateAccess:
            "lock.fill"
        case .internalAccess:
            "shield.lefthalf.filled"
        case .publicAccess:
            "globe"
        case .unknown:
            "questionmark.circle"
        }
    }
}

nonisolated struct ProjectNamespace:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let name: String
    let path: String
    let kind: String
    let fullPath: String

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case path
        case kind
        case fullPath = "full_path"
    }
}

nonisolated enum ProjectFeatureAccessLevel:
    Decodable,
    Equatable,
    Sendable
{
    case disabled
    case privateAccess
    case enabled
    case unknown(String)

    init(from decoder: any Decoder) throws {
        let container =
            try decoder.singleValueContainer()
        let value = try container.decode(
            String.self
        )
        .trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        .lowercased()

        self = switch value {
        case "disabled":
            .disabled
        case "private":
            .privateAccess
        case "enabled":
            .enabled
        default:
            .unknown(value)
        }
    }

    var isDisabled: Bool {
        self == .disabled
    }
}
