import AppIntents
import WidgetKit

/// One timeline entry: the resolved state plus how to label it.
struct SnapshotEntry: TimelineEntry {
    let date: Date
    let state: WidgetState
    /// Only shown when the user explicitly picked an account.
    let showsAccountLabel: Bool
}

struct AccountEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation =
        "Account"
    static let defaultQuery = AccountQuery()

    let id: String
    let label: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(label)")
    }

    init(snapshot: SharedSnapshot) {
        id = snapshot.accountID
        label = snapshot.accountLabel ?? "Account"
    }
}

struct AccountQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws
        -> [AccountEntity]
    {
        allAccounts().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [AccountEntity] {
        allAccounts()
    }

    private func allAccounts() -> [AccountEntity] {
        (SnapshotStore.appGroup()?.loadAll() ?? [])
            .sorted { $0.accountID < $1.accountID }
            .map(AccountEntity.init(snapshot:))
    }
}

struct SelectAccountIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Account"
    static let description = IntentDescription(
        "Choose which account the widget shows. Leave empty for the most recently updated one."
    )

    @Parameter(title: "Account")
    var account: AccountEntity?
}

/// Reads the snapshot and the Pro flag from the App Group. No network:
/// the app keeps the snapshot fresh and reloads timelines when it or
/// the Pro flag changes.
struct SnapshotProvider: AppIntentTimelineProvider {
    /// Safety net in case the app has not run for a while.
    private static let refreshInterval: TimeInterval = 30 * 60

    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(
            date: .now,
            state: .content(WidgetFixtures.snapshot),
            showsAccountLabel: false
        )
    }

    func snapshot(
        for configuration: SelectAccountIntent,
        in context: Context
    ) async -> SnapshotEntry {
        // The widget gallery shows sample content, even without Pro.
        if context.isPreview {
            return placeholder(in: context)
        }
        return entry(for: configuration)
    }

    func timeline(
        for configuration: SelectAccountIntent,
        in context: Context
    ) async -> Timeline<SnapshotEntry> {
        Timeline(
            entries: [entry(for: configuration)],
            policy: .after(.now.addingTimeInterval(Self.refreshInterval))
        )
    }

    private func entry(
        for configuration: SelectAccountIntent
    ) -> SnapshotEntry {
        let store = SnapshotStore.appGroup()
        let isProActive =
            AppGroupProEntitlementStore.appGroup()?.isProActive ?? false
        let preferredID = configuration.account?.id

        // Decode only the chosen snapshot when there is one.
        let chosen = preferredID.flatMap {
            store?.load(accountID: $0)
        }
        let snapshots = chosen.map { [$0] } ?? store?.loadAll() ?? []

        return SnapshotEntry(
            date: .now,
            state: WidgetState.resolve(
                isProActive: isProActive,
                snapshots: snapshots,
                preferredAccountID: preferredID
            ),
            showsAccountLabel: chosen != nil
        )
    }
}
