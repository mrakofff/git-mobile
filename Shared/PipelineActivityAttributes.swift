import ActivityKit
import Foundation

/// Coarse pipeline state for the Live Activity, reduced from the raw
/// CI status so the extension needs no GitLab types.
nonisolated enum PipelineActivityStatus:
    String,
    Codable,
    Hashable,
    Sendable
{
    /// Created, pending, preparing, scheduled, waiting for a resource.
    case waiting
    case running
    case canceling
    case passed
    case failed
    case canceled
    case skipped
    /// Blocked on a manual job; nothing changes until the user acts.
    case manual
    case unknown

    /// The pipeline is still moving, so the activity keeps updating.
    var isActive: Bool {
        switch self {
        case .waiting, .running, .canceling: true
        case .passed, .failed, .canceled, .skipped, .manual,
             .unknown: false
        }
    }

    var title: String {
        switch self {
        case .waiting: "Pending"
        case .running: "Running"
        case .canceling: "Canceling"
        case .passed: "Passed"
        case .failed: "Failed"
        case .canceled: "Canceled"
        case .skipped: "Skipped"
        case .manual: "Manual"
        case .unknown: "Unknown"
        }
    }
}

/// Live Activity for one tracked pipeline. Started and updated by the
/// app (no push); the UI lives in the widgets extension.
nonisolated struct PipelineActivityAttributes:
    ActivityAttributes
{
    struct ContentState: Codable, Hashable {
        var status: PipelineActivityStatus
        /// Stage that is running now, or the failed one once finished.
        var stage: String?
        var completedJobs: Int
        var totalJobs: Int
        /// Timer base while the pipeline is active.
        var startedAt: Date?
        /// Final duration once the pipeline finished.
        var duration: TimeInterval?

        /// 0...1, or `nil` when no jobs are known yet.
        var progress: Double? {
            guard totalJobs > 0 else {
                return nil
            }
            return min(
                1,
                Double(completedJobs) / Double(totalJobs)
            )
        }
    }

    /// `group/project`.
    var projectPath: String
    var ref: String
    /// Project-scoped pipeline number shown as `#123`.
    var pipelineNumber: Int
    var webURL: URL?

    /// Tapping the activity opens the pipeline through the app's
    /// regular deep-link pipeline.
    var deepLink: URL? {
        webURL.map(SharedDeepLink.content)
    }
}
