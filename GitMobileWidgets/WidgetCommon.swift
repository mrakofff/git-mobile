import SwiftUI
import WidgetKit

/// Shared chrome: resolves the entry state into the Pro placeholder,
/// the "no snapshot" placeholder, or the widget's own content, and
/// applies the system widget background.
struct WidgetStateView<Content: View>: View {
    let entry: SnapshotEntry
    @ViewBuilder let content: (SharedSnapshot) -> Content

    var body: some View {
        Group {
            switch entry.state {
            case .proRequired:
                WidgetProPlaceholder()
            case .noSnapshot:
                WidgetUnavailablePlaceholder()
            case let .content(snapshot):
                content(snapshot)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

/// Compact "Pro" placeholder that opens the paywall.
struct WidgetProPlaceholder: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetURL(SharedAppAction.paywall.url)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "lock.fill")
            }
        case .accessoryRectangular, .accessoryInline:
            Label("Git Mobile Pro", systemImage: "lock.fill")
                .font(.headline)
        default:
            VStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
                Text("Git Mobile Pro")
                    .font(.headline)
                Text("Unlock widgets")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Shown when no readable snapshot exists yet.
struct WidgetUnavailablePlaceholder: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "tray")
            }
        case .accessoryRectangular, .accessoryInline:
            Label("Open Git Mobile", systemImage: "tray")
                .font(.headline)
        default:
            VStack(spacing: 6) {
                Image(systemName: "tray")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("Nothing to show yet")
                    .font(.headline)
                Text("Open Git Mobile to load your work")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Title row shared by the list widgets: icon, title, optional account
/// label, and a trailing count.
struct WidgetHeader: View {
    let title: String
    let systemImage: String
    var accountLabel: String?
    var count: Int?
    var countTint: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .foregroundStyle(.tint)
            Text(title)
                .lineLimit(1)
            if let accountLabel {
                Text(accountLabel)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let count {
                Text(count, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(countTint)
            }
        }
        .font(.caption.weight(.semibold))
    }
}

/// Compact age ("30m ago") for list rows.
struct WidgetAge: View {
    let date: Date

    var body: some View {
        Text(
            date,
            format: .relative(
                presentation: .numeric,
                unitsStyle: .narrow
            )
        )
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// "–" while a count has not loaded yet.
func countText(_ value: Int?) -> String {
    value.map { $0.formatted() } ?? "–"
}

extension SharedSnapshot.Item {
    /// Tapping a row opens its web URL through the app's regular
    /// deep-link pipeline; without a URL it falls back to `fallback`.
    func link(fallback: SharedAppAction) -> URL {
        webURL.map(SharedDeepLink.content) ?? fallback.url
    }
}

/// SF Symbol and color for a raw CI status.
struct PipelineStatusStyle {
    let systemImage: String
    let color: Color

    init(status: String) {
        switch status {
        case "success":
            systemImage = "checkmark.circle.fill"
            color = .green
        case "failed":
            systemImage = "xmark.circle.fill"
            color = .red
        case "running":
            systemImage = "arrow.triangle.2.circlepath.circle.fill"
            color = .blue
        case "pending", "created", "preparing",
            "waiting_for_resource", "scheduled":
            systemImage = "clock.fill"
            color = .orange
        case "manual":
            systemImage = "hand.tap.fill"
            color = .secondary
        default:
            systemImage = "slash.circle.fill"
            color = .secondary
        }
    }
}
