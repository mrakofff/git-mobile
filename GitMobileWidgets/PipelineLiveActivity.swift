import ActivityKit
import SwiftUI
import WidgetKit

/// Lock screen and Dynamic Island UI for a tracked pipeline. The app
/// starts and updates the activity; tapping it opens the pipeline.
struct PipelineLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(
            for: PipelineActivityAttributes.self
        ) { context in
            PipelineLockScreenView(
                attributes: context.attributes,
                state: context.state,
                isStale: context.isStale
            )
            .widgetURL(context.attributes.deepLink)
        } dynamicIsland: { context in
            let style = PipelineActivityStyle(
                status: context.state.status
            )
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PipelineStatusIcon(status: context.state.status)
                        .font(.title2)
                }
                DynamicIslandExpandedRegion(.center) {
                    PipelineTitle(
                        attributes: context.attributes,
                        centered: true
                    )
                }
                DynamicIslandExpandedRegion(.trailing) {
                    PipelineElapsed(state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    PipelineProgressBlock(
                        state: context.state,
                        isStale: context.isStale
                    )
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                PipelineStatusIcon(status: context.state.status)
            } compactTrailing: {
                PipelineCompactTrailing(state: context.state)
            } minimal: {
                PipelineStatusIcon(status: context.state.status)
            }
            .widgetURL(context.attributes.deepLink)
            .keylineTint(style.color)
        }
    }
}

// MARK: - Style

struct PipelineActivityStyle {
    let systemImage: String
    let color: Color

    init(status: PipelineActivityStatus) {
        switch status {
        case .passed:
            systemImage = "checkmark.circle.fill"
            color = .green
        case .failed:
            systemImage = "xmark.circle.fill"
            color = .red
        case .running:
            systemImage = "arrow.triangle.2.circlepath.circle.fill"
            color = .blue
        case .waiting:
            systemImage = "clock.fill"
            color = .orange
        case .canceling, .canceled:
            systemImage = "stop.circle.fill"
            color = .secondary
        case .manual:
            systemImage = "hand.tap.fill"
            color = .orange
        case .skipped, .unknown:
            systemImage = "slash.circle.fill"
            color = .secondary
        }
    }
}

// MARK: - Pieces

private struct PipelineStatusIcon: View {
    let status: PipelineActivityStatus

    var body: some View {
        let style = PipelineActivityStyle(status: status)
        Image(systemName: style.systemImage)
            .foregroundStyle(style.color)
            .accessibilityLabel(status.title)
    }
}

private struct PipelineTitle: View {
    let attributes: PipelineActivityAttributes
    var centered = false

    var body: some View {
        VStack(
            alignment: centered ? .center : .leading,
            spacing: 1
        ) {
            Text(attributes.projectPath)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.head)
            Text(verbatim: "#\(attributes.pipelineNumber) · \(attributes.ref)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

/// Running timer while active; final duration (or the status) after.
private struct PipelineElapsed: View {
    let state: PipelineActivityAttributes.ContentState

    var body: some View {
        Group {
            if state.status.isActive, let startedAt = state.startedAt {
                Text(startedAt, style: .timer)
            } else if let duration = state.duration {
                Text(
                    Duration.seconds(duration.rounded()),
                    format: .units(
                        allowed: [.hours, .minutes, .seconds],
                        width: .narrow,
                        maximumUnitCount: 2
                    )
                )
            } else {
                Text(state.status.title)
            }
        }
        .font(.subheadline.weight(.medium))
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .frame(maxWidth: 72, alignment: .trailing)
    }
}

private struct PipelineCompactTrailing: View {
    let state: PipelineActivityAttributes.ContentState

    var body: some View {
        Group {
            if state.status.isActive, state.totalJobs > 0 {
                Text(verbatim: "\(state.completedJobs)/\(state.totalJobs)")
            } else {
                Text(state.status.title)
            }
        }
        .font(.caption.weight(.semibold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// Progress bar plus the current stage and the freshness note.
private struct PipelineProgressBlock: View {
    let state: PipelineActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        let style = PipelineActivityStyle(status: state.status)
        VStack(alignment: .leading, spacing: 5) {
            if let progress = state.progress {
                ProgressView(value: progress)
                    .tint(style.color)
            }
            HStack(spacing: 6) {
                Text(summary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if isStale, state.status.isActive {
                    Label(
                        "Open Git Mobile to refresh",
                        systemImage: "arrow.clockwise"
                    )
                    .lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var summary: String {
        var parts = [state.status.title]
        if let stage = state.stage {
            parts.append(stage)
        }
        if state.totalJobs > 0 {
            parts.append("\(state.completedJobs)/\(state.totalJobs) jobs")
        }
        return parts.joined(separator: " · ")
    }
}

private struct PipelineLockScreenView: View {
    let attributes: PipelineActivityAttributes
    let state: PipelineActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                PipelineStatusIcon(status: state.status)
                    .font(.title2)
                PipelineTitle(attributes: attributes)
                Spacer(minLength: 4)
                PipelineElapsed(state: state)
            }
            PipelineProgressBlock(state: state, isStale: isStale)
        }
        .padding(14)
    }
}

// MARK: - Previews

private enum PipelineActivityPreviewData {
    static let attributes = PipelineActivityAttributes(
        projectPath: "acme/payments-api",
        ref: "main",
        pipelineNumber: 4821,
        webURL: URL(
            string:
                "https://gitlab.com/acme/payments-api/-/pipelines/1"
        )
    )
    static let running = PipelineActivityAttributes.ContentState(
        status: .running,
        stage: "test",
        completedJobs: 3,
        totalJobs: 8,
        startedAt: .now.addingTimeInterval(-185),
        duration: nil
    )
    static let failed = PipelineActivityAttributes.ContentState(
        status: .failed,
        stage: "test",
        completedJobs: 5,
        totalJobs: 8,
        startedAt: nil,
        duration: 312
    )
    static let passed = PipelineActivityAttributes.ContentState(
        status: .passed,
        stage: nil,
        completedJobs: 8,
        totalJobs: 8,
        startedAt: nil,
        duration: 421
    )
}

#Preview(
    "Lock screen",
    as: .content,
    using: PipelineActivityPreviewData.attributes
) {
    PipelineLiveActivity()
} contentStates: {
    PipelineActivityPreviewData.running
    PipelineActivityPreviewData.failed
    PipelineActivityPreviewData.passed
}

#Preview(
    "Island expanded",
    as: .dynamicIsland(.expanded),
    using: PipelineActivityPreviewData.attributes
) {
    PipelineLiveActivity()
} contentStates: {
    PipelineActivityPreviewData.running
    PipelineActivityPreviewData.passed
}
