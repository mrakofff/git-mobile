import ActivityKit
import SwiftUI
import WidgetKit

/// Lock screen and Dynamic Island UI for a tracked pipeline. The app
/// starts and updates the activity; tapping it opens the pipeline and
/// tapping a stage opens the pipeline with that stage expanded.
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
                    PipelineStageBlock(
                        attributes: context.attributes,
                        state: context.state,
                        isStale: context.isStale
                    )
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                PipelineStatusIcon(status: context.state.status)
            } compactTrailing: {
                PipelineElapsed(state: context.state, compact: true)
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

    init(stage: PipelineStageSummary.Status) {
        switch stage {
        case .passed:
            systemImage = "checkmark.circle.fill"
            color = .green
        case .failed:
            systemImage = "xmark.circle.fill"
            color = .red
        case .running:
            systemImage = "arrow.triangle.2.circlepath.circle.fill"
            color = .blue
        case .pending:
            systemImage = "circle.dashed"
            color = .secondary
        case .canceled:
            systemImage = "stop.circle.fill"
            color = .secondary
        case .manual:
            systemImage = "hand.tap.fill"
            color = .orange
        case .skipped:
            systemImage = "forward.circle.fill"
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
            // WidgetKit проигрывает indefinite-эффекты сам, обновления из
            // приложения не нужны.
            .symbolEffect(.rotate, isActive: status == .running)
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
                .truncationMode(.middle)
        }
    }
}

/// Self-running timer while active (no updates needed from the app);
/// the final duration, or the status, once finished.
private struct PipelineElapsed: View {
    let state: PipelineActivityAttributes.ContentState
    var compact = false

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
        .font(
            compact
                ? .caption.weight(.semibold)
                : .subheadline.weight(.medium)
        )
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: compact ? 52 : 72, alignment: .trailing)
    }
}

/// One tappable chip per stage. Few stages get a name next to the
/// icon; many stages show icons only so the row never overflows.
private struct PipelineStageStrip: View {
    let attributes: PipelineActivityAttributes
    let state: PipelineActivityAttributes.ContentState

    private var showsNames: Bool {
        state.stages.count <= 4 && state.hiddenStages == 0
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(
                Array(state.stages.enumerated()),
                id: \.offset
            ) { index, stage in
                chip(stage, index: index)
            }
            if state.hiddenStages > 0 {
                Text(verbatim: "+\(state.hiddenStages)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
        }
    }

    @ViewBuilder
    private func chip(
        _ stage: PipelineStageSummary,
        index: Int
    ) -> some View {
        let style = PipelineActivityStyle(stage: stage.status)
        let label = HStack(spacing: 4) {
            Image(systemName: style.systemImage)
                .foregroundStyle(style.color)
            if showsNames {
                Text(stage.name)
                    .lineLimit(1)
            }
        }
        .font(.caption2.weight(.medium))
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(.fill.tertiary, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stage.name), \(stage.status.title)")

        if let url = attributes.deepLink(stageIndex: index) {
            Link(destination: url) { label }
        } else {
            label
        }
    }
}

/// Stage strip, job progress bar and a one-line summary.
private struct PipelineStageBlock: View {
    let attributes: PipelineActivityAttributes
    let state: PipelineActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        let style = PipelineActivityStyle(status: state.status)
        VStack(alignment: .leading, spacing: 6) {
            if !state.stages.isEmpty {
                PipelineStageStrip(
                    attributes: attributes,
                    state: state
                )
            }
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

    /// `Running · test · 2/4 stages` or `Failed in test · 2/4 stages`.
    private var summary: String {
        var parts: [String] = []
        switch (state.status, state.stage) {
        case let (.failed, stage?):
            parts.append("Failed in \(stage)")
        case let (status, stage?):
            parts.append(status.title)
            parts.append(stage)
        case let (status, nil):
            parts.append(status.title)
        }
        if state.stagesTotal > 0 {
            parts.append(
                "\(state.stagesDone)/\(state.stagesTotal) stages"
            )
        } else if state.totalJobs > 0 {
            parts.append(
                "\(state.completedJobs)/\(state.totalJobs) jobs"
            )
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
            PipelineStageBlock(
                attributes: attributes,
                state: state,
                isStale: isStale
            )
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

    static func stage(
        _ name: String,
        _ status: PipelineStageSummary.Status,
        _ done: UInt8,
        _ total: UInt8
    ) -> PipelineStageSummary {
        PipelineStageSummary(
            name: name,
            status: status,
            done: done,
            total: total
        )
    }

    static let running = PipelineActivityAttributes.ContentState(
        status: .running,
        stage: "test",
        stages: [
            stage("build", .passed, 1, 1),
            stage("test", .running, 1, 3),
            stage("review", .pending, 0, 1),
            stage("deploy", .pending, 0, 2),
        ],
        stagesDone: 1,
        stagesTotal: 4,
        completedJobs: 2,
        totalJobs: 7,
        startedAt: .now.addingTimeInterval(-185)
    )
    static let failed = PipelineActivityAttributes.ContentState(
        status: .failed,
        stage: "test",
        stages: [
            stage("build", .passed, 1, 1),
            stage("test", .failed, 2, 3),
            stage("review", .skipped, 0, 1),
            stage("deploy", .skipped, 0, 2),
        ],
        stagesDone: 3,
        stagesTotal: 4,
        completedJobs: 4,
        totalJobs: 7,
        duration: 312
    )
    static let passed = PipelineActivityAttributes.ContentState(
        status: .passed,
        stages: [
            stage("build", .passed, 1, 1),
            stage("test", .passed, 3, 3),
            stage("deploy", .passed, 2, 2),
        ],
        stagesDone: 3,
        stagesTotal: 3,
        completedJobs: 6,
        totalJobs: 6,
        duration: 421
    )
    static let manyStages = PipelineActivityAttributes.ContentState(
        status: .running,
        stage: "integration",
        stages: (1...8).map {
            stage(
                "s\($0)",
                $0 < 4 ? .passed : ($0 == 4 ? .running : .pending),
                1,
                1
            )
        },
        hiddenStages: 3,
        stagesDone: 3,
        stagesTotal: 11,
        completedJobs: 5,
        totalJobs: 18,
        startedAt: .now.addingTimeInterval(-1260)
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
    PipelineActivityPreviewData.manyStages
}

#Preview(
    "Island expanded",
    as: .dynamicIsland(.expanded),
    using: PipelineActivityPreviewData.attributes
) {
    PipelineLiveActivity()
} contentStates: {
    PipelineActivityPreviewData.running
    PipelineActivityPreviewData.failed
}
