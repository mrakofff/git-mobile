import SwiftUI
import WidgetKit

struct NeedsAttentionWidget: Widget {
    static let kind = "GitMobile.NeedsAttention"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: Self.kind,
            intent: SelectAccountIntent.self,
            provider: SnapshotProvider()
        ) { entry in
            WidgetStateView(entry: entry) { snapshot in
                NeedsAttentionView(
                    snapshot: snapshot,
                    accountLabel: entry.showsAccountLabel
                        ? snapshot.accountLabel : nil
                )
            }
        }
        .configurationDisplayName("Needs attention")
        .description("Merge requests, reviews and todos waiting for you.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct AttentionTile: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    let tint: Color
    let value: Int?
    let action: SharedAppAction

    static func tiles(for counts: SharedSnapshot.Counts) -> [Self] {
        [
            Self(
                id: "mrs",
                title: "MRs",
                systemImage: "arrow.triangle.merge",
                tint: .accentColor,
                value: counts.assignedMergeRequests,
                action: .mergeRequests
            ),
            Self(
                id: "review",
                title: "Review",
                systemImage: "eye",
                tint: .pink,
                value: counts.reviewRequests,
                action: .reviewQueue
            ),
            Self(
                id: "todos",
                title: "Todos",
                systemImage: "checkmark.circle",
                tint: .orange,
                value: counts.todos,
                action: .inbox
            ),
        ]
    }
}

struct NeedsAttentionView: View {
    @Environment(\.widgetFamily) private var family

    let snapshot: SharedSnapshot
    var accountLabel: String?

    private var tiles: [AttentionTile] {
        AttentionTile.tiles(for: snapshot.counts)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(
                title: "Needs attention",
                systemImage: "bell.badge.fill",
                accountLabel: family == .systemSmall ? nil : accountLabel
            )
            if family == .systemSmall {
                smallRows
            } else {
                mediumTiles
            }
        }
        .widgetURL(SharedAppAction.inbox.url)
    }

    /// Small widgets have a single tap target, so rows are plain.
    private var smallRows: some View {
        VStack(spacing: 6) {
            ForEach(tiles) { tile in
                HStack(spacing: 6) {
                    Image(systemName: tile.systemImage)
                        .foregroundStyle(tile.tint)
                        .frame(width: 18)
                    Text(tile.title)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(countText(tile.value))
                        .font(.title3.bold())
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                }
                .font(.subheadline)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var mediumTiles: some View {
        HStack(spacing: 8) {
            ForEach(tiles) { tile in
                Link(destination: tile.action.url) {
                    VStack(alignment: .leading, spacing: 2) {
                        Image(systemName: tile.systemImage)
                            .foregroundStyle(tile.tint)
                        Spacer(minLength: 0)
                        Text(countText(tile.value))
                            .font(.largeTitle.bold())
                            .monospacedDigit()
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                        Text(tile.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity,
                        alignment: .leading
                    )
                    .padding(10)
                    .background(
                        .fill.quaternary,
                        in: .rect(cornerRadius: 14)
                    )
                }
            }
        }
    }
}

#Preview("Small", as: .systemSmall) {
    NeedsAttentionWidget()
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
    SnapshotEntry(date: .now, state: .noSnapshot, showsAccountLabel: false)
    SnapshotEntry(date: .now, state: .proRequired, showsAccountLabel: false)
}

#Preview("Medium", as: .systemMedium) {
    NeedsAttentionWidget()
} timeline: {
    SnapshotEntry(
        date: .now,
        state: .content(WidgetFixtures.snapshot),
        showsAccountLabel: true
    )
    SnapshotEntry(
        date: .now,
        state: .content(WidgetFixtures.empty),
        showsAccountLabel: false
    )
}
