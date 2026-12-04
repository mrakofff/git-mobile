import Foundation
import Testing
@testable import GitMobile

/// `relay/fixtures/register/*.json` are the registrations the relay's API
/// tests accept; the app must encode exactly these bodies.
@Suite("Relay registration wire format")
@MainActor
struct RelayRegistrationFixtureTests {
    private nonisolated static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // Relay
        .deletingLastPathComponent()  // Core
        .deletingLastPathComponent()  // GitMobileTests
        .deletingLastPathComponent()  // repo root
        .appendingPathComponent("relay/fixtures/register")

    private func fixture(_ name: String) throws -> [String: Any] {
        let data = try Data(
            contentsOf: Self.directory.appendingPathComponent("\(name).json")
        )
        return try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
    }

    private func encoded(_ registration: RelayLiveActivityRegistration) throws -> [String: Any] {
        let data = try #require(RelayClient.encode(registration))
        return try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
    }

    @Test("A GitLab registration matches the shared fixture")
    func gitLab() throws {
        let registration = RelayLiveActivityRegistration(
            activityID: "activity-1",
            pushToken: String(repeating: "ab", count: 32),
            environment: "sandbox",
            target: .gitlab(projectID: 1, pipelineID: 2),
            attributes: RelayActivityAttributes(
                PipelineActivityAttributes(
                    projectPath: "acme/web",
                    ref: "main",
                    pipelineNumber: 7,
                    webURL: URL(string: "https://gitlab.example.com/p/1")
                )
            )
        )
        #expect(
            NSDictionary(dictionary: try encoded(registration))
                .isEqual(to: try fixture("gitlab"))
        )
    }

    @Test("A GitHub registration matches the shared fixture")
    func gitHub() throws {
        let registration = RelayLiveActivityRegistration(
            activityID: "activity-2",
            pushToken: String(repeating: "cd", count: 32),
            environment: "production",
            target: .github(owner: "acme", repo: "web", runID: 99),
            attributes: RelayActivityAttributes(
                PipelineActivityAttributes(
                    projectPath: "acme/web",
                    ref: "main",
                    pipelineNumber: 5,
                    webURL: URL(string: "https://github.com/acme/web/actions/runs/99")
                )
            )
        )
        #expect(
            NSDictionary(dictionary: try encoded(registration))
                .isEqual(to: try fixture("github"))
        )
    }
}
