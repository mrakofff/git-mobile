import Foundation

/// A standing request to track pipelines in the app: every pipeline of
/// a project (`ref == nil`) or of one branch/tag. The app polls while
/// it is open and keeps one Live Activity per subscription, for the
/// latest running pipeline. There is no push, so nothing starts while
/// the app is closed.
nonisolated struct PipelineSubscription:
    Codable,
    Hashable,
    Identifiable,
    Sendable
{
    let accountID: GitLabAccountID
    let projectID: Int
    /// `group/project`, for display.
    let projectPath: String
    /// Branch or tag; `nil` follows the whole project.
    let ref: String?

    var id: String {
        "\(accountID)|\(projectID)|\(ref ?? "*")"
    }

    var title: String {
        ref.map { "\(projectPath) · \($0)" } ?? projectPath
    }

    func matches(_ pipeline: GitLabPipeline) -> Bool {
        pipeline.projectID == projectID
            && (ref == nil || pipeline.ref == ref)
    }
}

/// The one symbol for "follow this pipeline live" across the app.
enum PipelineTrackingSymbol {
    static let name = "dot.radiowaves.left.and.right"
}

/// Where subscriptions live between launches.
@MainActor
protocol PipelineSubscriptionStoring {
    func load() -> [PipelineSubscription]
    func save(_ subscriptions: [PipelineSubscription])
}

@MainActor
struct UserDefaultsPipelineSubscriptionStore:
    PipelineSubscriptionStoring
{
    private let defaults: UserDefaults
    private let key = "pipelineSubscriptions.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> [PipelineSubscription] {
        guard
            let data = defaults.data(forKey: key),
            let subscriptions = try? JSONDecoder().decode(
                [PipelineSubscription].self,
                from: data
            )
        else {
            return []
        }
        return subscriptions
    }

    func save(_ subscriptions: [PipelineSubscription]) {
        defaults.set(
            try? JSONEncoder().encode(subscriptions),
            forKey: key
        )
    }
}

/// Finds the newest pipeline of a project, optionally for one ref.
nonisolated protocol GitLabProjectPipelineFinding: Sendable {
    func latestPipeline(
        projectID: Int,
        ref: String?
    ) async throws(ProviderError) -> GitLabPipeline?
}
