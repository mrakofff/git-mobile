import SwiftUI
import WidgetKit

/// Lock screen accessories: Inbox count (circular) and the top review
/// request (rectangular).
struct LockScreenWidget: Widget {
    static let kind = "GitMobile.LockScreen"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: Self.kind,
            intent: SelectAccountIntent.self,
            provider: SnapshotProvider()
        ) { entry in
            WidgetStateView(entry: entry) { snapshot in
                LockScreenView(snapshot: snapshot)
            }
        }
        .configurationDisplayName("Inbox & reviews")
        .description("Your inbox count or the next merge request to review.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

struct LockScreenView: View {
    @Environment(\.widgetFamily) private var family

    let snapshot: SharedSnapshot

    var body: some View {
        switch family {
        case .accessoryCircular:
            circular
        default:
            rectangular
        }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "tray.fill")
                    .font(.caption2)
                Text(countText(snapshot.counts.todos))
                    .font(.headline)
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
            }
        }
        .widgetURL(SharedAppAction.inbox.url)
    }

    @ViewBuilder
    private var rectangular: some View {
        if let item = snapshot.reviewRequests.first {
            VStack(alignment: .leading, spacing: 1) {
                Label(
                    "Review · \(countText(snapshot.counts.reviewRequests))",
                    systemImage: "eye"
                )
                .font(.caption2)
                .widgetAccentable()
                Text(item.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(item.project)
                    .font(.caption2)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(item.link(fallback: .reviewQueue))
        } else {
            VStack(alignment: .leading, spacing: 1) {
                Label("Review", systemImage: "eye")
                    .font(.caption2)
                    .widgetAccentable()
                Text("Nothing to review")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(SharedAppAction.reviewQueue.url)
        }
    }
}

#Preview("Circular", as: .accessoryCircular) {
    LockScreenWidget()
} timeline: {
    SnapshotEntry(
        date: .now,
        state: .content(WidgetFixtures.snapshot),
        showsAccountLabel: false
    )
}

#Preview("Rectangular", as: .accessoryRectangular) {
    LockScreenWidget()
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
