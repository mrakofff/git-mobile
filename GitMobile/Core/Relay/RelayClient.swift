import Foundation

/// One tracked pipeline handed to the relay: the identifiers that let
/// the relay match an incoming webhook to the activity, plus the static
/// attributes the Live Activity shows. No Git credential ever goes into
/// it. Mirrors `relay/CONTRACT.md` → `POST /v1/live-activities`.
nonisolated struct RelayLiveActivityRegistration:
    Equatable,
    Encodable,
    Sendable
{
    enum Target: Equatable, Sendable {
        case gitlab(projectID: Int, pipelineID: Int)
        case github(owner: String, repo: String, runID: Int)
        case bitbucket(workspace: String, repoSlug: String, pipelineUUID: String)

        /// Wire value of `provider` in `relay/CONTRACT.md`.
        var provider: String {
            switch self {
            case .gitlab: "gitlab"
            case .github: "github"
            case .bitbucket: "bitbucket"
            }
        }

        /// The project (not the pipeline) the webhook lives on.
        var projectIdentifier: String {
            switch self {
            case let .gitlab(projectID, _):
                "gitlab:\(projectID)"
            case let .github(owner, repo, _):
                "github:\(owner)/\(repo)".lowercased()
            case let .bitbucket(workspace, repoSlug, _):
                "bitbucket:\(workspace)/\(repoSlug)".lowercased()
            }
        }
    }

    let activityID: String
    let pushToken: String
    /// `sandbox` for developer builds, `production` once a build is
    /// signed for TestFlight or the App Store. The decode helper keeps
    /// the wire spelling from the contract.
    let environment: String
    let target: Target
    let attributes: RelayActivityAttributes
}

/// Static part of the activity, mirrored from
/// `PipelineActivityAttributes`.
nonisolated struct RelayActivityAttributes:
    Equatable,
    Codable,
    Sendable
{
    var projectPath: String
    var ref: String
    var pipelineNumber: Int
    var webURL: URL?

    init(_ attributes: PipelineActivityAttributes) {
        projectPath = attributes.projectPath
        ref = attributes.ref
        pipelineNumber = attributes.pipelineNumber
        webURL = attributes.webURL
    }
}

extension RelayLiveActivityRegistration.Target:
    Encodable
{
    private enum CodingKeys: String, CodingKey {
        case projectID, pipelineID
        case owner, repo, runID
        case workspace, repoSlug, pipelineUUID
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .gitlab(projectID, pipelineID):
            try container.encode(projectID, forKey: .projectID)
            try container.encode(pipelineID, forKey: .pipelineID)
        case let .github(owner, repo, runID):
            try container.encode(owner, forKey: .owner)
            try container.encode(repo, forKey: .repo)
            try container.encode(runID, forKey: .runID)
        case let .bitbucket(workspace, repoSlug, pipelineUUID):
            try container.encode(workspace, forKey: .workspace)
            try container.encode(repoSlug, forKey: .repoSlug)
            try container.encode(pipelineUUID, forKey: .pipelineUUID)
        }
    }
}

nonisolated struct RelayEnvironment:
    Equatable,
    Sendable
{
    let rawValue: String

    /// Local developer builds talk to the APNs sandbox; TestFlight and
    /// App Store builds talk to production. Compile-time DEBUG covers
    /// the personal builds; cibuild/App Store archives are Release.
    /// A manually archived Release still reports production — for those
    /// the relay sees 410/BadDeviceToken and stops at once, which is
    /// the safe failure direction.
    static func current(isDebugConfiguration: Bool) -> RelayEnvironment {
        isDebugConfiguration
            ? RelayEnvironment(rawValue: "sandbox")!
            : RelayEnvironment(rawValue: "production")!
    }

    init?(rawValue: String) {
        switch rawValue {
        case "sandbox", "production":
            self.rawValue = rawValue
        default:
            return nil
        }
    }
}

/// Talks to the update relay: registers a Live Activity push token so
/// webhook events can keep the card fresh in the background, and
/// unregisters it.
/// Requests carry `X-Install-Id` + `Authorization: Bearer` from
/// `RelayInstallIdentity`. A well-behaved failure mode matters more
/// than completeness here: every failure is swallowed into `nil`/`false`
/// and the app keeps updating locally.
@MainActor
final class RelayClient {
    private let baseURL: URL
    private let session: URLSession
    private let identityProvider: @MainActor () throws -> RelayInstallIdentity

    init(
        baseURL: URL,
        session: URLSession = RelayClient.urlSession,
        identityProvider: @escaping @MainActor () throws -> RelayInstallIdentity = {
            try RelayInstallIdentity.loadOrCreate()
        }
    ) {
        self.baseURL = baseURL
        self.session = session
        self.identityProvider = identityProvider
    }

    static var urlSession: URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }

    /// Registers or refreshes a tracked pipeline. Returns the webhook
    /// URL the relay wants the Git host to post to (`hookURL`), or
    /// `nil` when the relay did not accept the registration; the caller
    /// stays local regardless.
    func register(
        _ registration: RelayLiveActivityRegistration
    ) async -> URL? {
        guard let body = Self.encode(registration) else {
            return nil
        }
        let url = baseURL.appendingPathComponent("v1/live-activities")
        guard
            let data = await send(.post, url: url, body: body),
            let response = try? JSONDecoder().decode(
                RegisterResponse.self,
                from: data
            ),
            let hookURL = URL(string: response.hookURL),
            ["https", "http"].contains(hookURL.scheme?.lowercased())
        else {
            return nil
        }
        return hookURL
    }

    private struct RegisterResponse: Decodable {
        let hookURL: String
    }

    /// Stops server-side tracking for an activity.
    func unregister(activityID: String) async {
        guard
            let encoded = activityID
                .addingPercentEncoding(
                    withAllowedCharacters: .urlPathAllowed
                )
        else {
            return
        }
        let url = baseURL.appendingPathComponent(
            "v1/live-activities/\(encoded)"
        )
        _ = await send(.delete, url: url, body: nil)
    }

    private enum Method: String {
        case post
        case delete
    }

    /// The response body when the relay answered 2xx; `nil` otherwise.
    private func send(
        _ method: Method,
        url: URL,
        body: Data?
    ) async -> Data? {
        guard let identity = try? identityProvider() else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(identity.installID.uuidString, forHTTPHeaderField: "X-Install-Id")
        request.setValue(identity.authorizationHeader, forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return nil
            }
            // 401 means the relay lost our row (restored from backup,
            // server reset). Delete and regenerate on next call.
            if http.statusCode == 401 {
                RelayInstallIdentity.delete()
            }
            return (200..<300).contains(http.statusCode) ? data : nil
        } catch {
            // Network hiccups are normal; the activity keeps updating
            // locally while the app is alive.
            return nil
        }
    }

    private static func encode(
        _ registration: RelayLiveActivityRegistration
    ) -> Data? {
        struct WireBody: Encodable {
            let activityID: String
            let pushToken: String
            let environment: String
            let provider: String
            let target: RelayLiveActivityRegistration.Target
            let attributes: RelayActivityAttributes
        }
        let wire = WireBody(
            activityID: registration.activityID,
            pushToken: registration.pushToken,
            environment: registration.environment,
            provider: registration.target.provider,
            target: registration.target,
            attributes: registration.attributes
        )
        return try? JSONEncoder().encode(wire)
    }
}
