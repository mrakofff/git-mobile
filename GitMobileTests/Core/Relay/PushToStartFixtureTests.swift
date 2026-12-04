import Foundation
import Testing
@testable import GitMobile

/// `relay/fixtures/push-to-start/*.json` are the bodies the relay's API
/// tests accept (the register) and send (the start push); the app must
/// encode the register exactly like the fixture and decode the start's
/// attributes and content state into the shared types.
@Suite("Relay push-to-start wire format")
@MainActor
struct PushToStartRegistrationFixtureTests {
    private nonisolated static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // Relay
        .deletingLastPathComponent()  // Core
        .deletingLastPathComponent()  // GitMobileTests
        .deletingLastPathComponent()  // repo root
        .appendingPathComponent("relay/fixtures/push-to-start")

    private func fixture(_ name: String) throws -> [String: Any] {
        let data = try Data(
            contentsOf: Self.directory.appendingPathComponent("\(name).json")
        )
        return try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
    }

    private func encoded(_ registration: RelayPushToStartRegistration)
        throws -> [String: Any]
    {
        let data = try #require(RelayClient.encode(registration))
        return try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
    }

    @Test("A GitLab push-to-start registration matches the shared fixture")
    func gitLab() throws {
        let registration = RelayPushToStartRegistration(
            pushToken: String(repeating: "ef", count: 32),
            environment: "sandbox",
            subscriptions: [
                RelayPushToStartSubscription(
                    target: .gitlab(projectID: 7),
                    ref: nil
                ),
                RelayPushToStartSubscription(
                    target: .gitlab(projectID: 9),
                    ref: "release"
                ),
            ]
        )
        #expect(
            NSDictionary(dictionary: try encoded(registration))
                .isEqual(to: try fixture("register-gitlab"))
        )
    }

    @Test("A GitHub push-to-start registration matches the shared fixture")
    func gitHub() throws {
        let registration = RelayPushToStartRegistration(
            pushToken: String(repeating: "ab", count: 33),
            environment: "production",
            subscriptions: [
                RelayPushToStartSubscription(
                    target: .github(owner: "acme", repo: "web"),
                    ref: nil
                )
            ]
        )
        #expect(
            NSDictionary(dictionary: try encoded(registration))
                .isEqual(to: try fixture("register-github"))
        )
    }

    /// The relay's start push must decode into the activity's static
    /// attributes and content state (defaults JSONSerializer settings —
    /// the same `JSONDecoder` ActivityKit uses).
    @Test("The GitLab start payload decodes into activity attributes")
    func startGitLab() throws {
        let data = try Data(
            contentsOf: Self.directory.appendingPathComponent(
                "start-gitlab.json"
            )
        )
        let aps = try #require(
            (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["aps"]
                as? [String: Any]
        )
        let attributes = try #require(aps["attributes"] as? [String: Any])
        let attributesData = try JSONSerialization.data(
            withJSONObject: attributes
        )
        let decoded = try JSONDecoder().decode(
            PipelineActivityAttributes.self,
            from: attributesData
        )
        #expect(decoded.projectPath == "acme/web")
        #expect(decoded.ref == "main")
        #expect(decoded.pipelineNumber == 3)
        #expect(
            decoded.webURL
                == URL(string: "https://gitlab.example.com/acme/web/-/pipelines/31")
        )

        let contentState = try #require(aps["content-state"] as? [String: Any])
        let stateData = try JSONSerialization.data(withJSONObject: contentState)
        let state = try JSONDecoder().decode(
            PipelineActivityAttributes.ContentState.self,
            from: stateData
        )
        #expect(state.status == .running)
        #expect(state.stages.count == 2)
        #expect(state.stages.first?.name == "build")
        #expect(state.stage == "build")
    }
}
