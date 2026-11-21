import SwiftUI
import WidgetKit

struct ReviewQueueWidget: Widget {
    static let kind = "GitMobile.ReviewQueue"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: Self.kind,
            intent: SelectAccountIntent.self,
            provider: SnapshotProvider()
        ) { entry in
            WidgetStateView(entry: entry) { snapshot in
                ReviewQueueView(
                    snapshot: snapshot,
                    accountLabel: entry.showsAccountLabel
                        ? snapshot.accountLabel : nil
                )
            }
        }
        .configurationDisplayName("Review queue")
        .description("Merge requests waiting for your review.")
        .supportedFamilies([
            .systemMedium, .systemLarge, .systemExtraLarge,
        ])
    }
}

struct ReviewQueueView: View {
    @Environment(\.widgetFamily) private var family

    let snapshot: SharedSnapshot
    var accountLabel: String?

    private var rowLimit: Int {
        switch family {
        case .systemExtraLarge: 8
        case .systemLarge: 6
        default: 2
        }
    }

    private var rows: [SharedSnapshot.Item] {
        Array(snapshot.reviewRequests.prefix(rowLimit))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Link(destination: SharedAppAction.reviewQueue.url) {
                WidgetHeader(
                    title: "Review queue",
                    systemImage: "eye",
                    accountLabel: accountLabel,
                    count: snapshot.counts.reviewRequests,
                    countTint: .pink
                )
            }
            if rows.isEmpty {
                Spacer(minLength: 0)
                Label("Nothing to review", systemImage: "checkmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else {
                ForEach(rows) { item in
                    Link(destination: item.link(fallback: .reviewQueue)) {
                        ReviewRow(item: item)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .widgetURL(SharedAppAction.reviewQueue.url)
    }
}

private struct ReviewRow: View {
    let item: SharedSnapshot.Item

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(item.project)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer(minLength: 4)
            if let updatedAt = item.updatedAt {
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
    ReviewQueueWidget()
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

#Preview("Large", as: .systemLarge) {
    ReviewQueueWidget()
} timeline: {
    SnapshotEntry(
        date: .now,
        state: .content(WidgetFixtures.snapshot),
        showsAccountLabel: true
    )
}
