import SwiftUI
import WidgetKit

struct PipelinesWidget: Widget {
    static let kind = "GitMobile.Pipelines"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: Self.kind,
            intent: SelectAccountIntent.self,
            provider: SnapshotProvider()
        ) { entry in
            WidgetStateView(entry: entry) { snapshot in
                PipelinesView(
                    snapshot: snapshot,
                    accountLabel: entry.showsAccountLabel
                        ? snapshot.accountLabel : nil
                )
            }
        }
        .configurationDisplayName("Pipelines")
        .description("Status of your latest pipelines.")
        .supportedFamilies([.systemMedium])
    }
}

struct PipelinesView: View {
    let snapshot: SharedSnapshot
    var accountLabel: String?

    private var rows: [SharedSnapshot.Pipeline] {
        Array(snapshot.pipelines.prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(
                title: "Pipelines",
                systemImage: "point.3.connected.trianglepath.dotted",
                accountLabel: accountLabel,
                count: snapshot.counts.failedPipelines.flatMap {
                    $0 > 0 ? $0 : nil
                },
                countTint: .red
            )
            if rows.isEmpty {
                Spacer(minLength: 0)
                Label("No recent pipelines", systemImage: "checkmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else {
                ForEach(rows) { pipeline in
                    if let url = pipeline.webURL {
                        Link(destination: SharedDeepLink.content(url)) {
                            PipelineRow(pipeline: pipeline)
                        }
                    } else {
                        PipelineRow(pipeline: pipeline)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

private struct PipelineRow: View {
    let pipeline: SharedSnapshot.Pipeline

    var body: some View {
        let style = PipelineStatusStyle(status: pipeline.status)
        HStack(spacing: 8) {
            Image(systemName: style.systemImage)
                .foregroundStyle(style.color)
            VStack(alignment: .leading, spacing: 1) {
                Text(pipeline.project)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.head)
                Text(pipeline.ref)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let updatedAt = pipeline.updatedAt {
                Text(updatedAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 52, alignment: .trailing)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: .rect(cornerRadius: 10))
    }
}

#Preview("Medium", as: .systemMedium) {
    PipelinesWidget()
} timeline: {
    SnapshotEntry(
        date: .now,
        state: .content(WidgetFixtures.snapshot),
        showsAccountLabel: false
    )
    SnapshotEntry(
        date: .now,
        state: .content(WidgetFixtures.empty),
        showsAccountLabel: false
    )
}
