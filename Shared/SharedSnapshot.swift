import Foundation

/// Identifiers shared between the app and its extensions.
nonisolated enum SharedAppGroup {
    static let identifier =
        "group.com.low-skilled-developers.git-mobile"
}

/// Compact, provider-neutral view of one account's work, written by the
/// app and read by extensions (widgets, Spotlight, intents). Extensions
/// never call the API: everything they show comes from this file.
///
/// Keep it small (tens of rows, not pages of API data). Any breaking
/// change must bump `currentSchemaVersion`.
nonisolated struct SharedSnapshot:
    Codable,
    Equatable,
    Sendable
{
    static let currentSchemaVersion = 2
    /// Maximum rows per list; writers truncate to this.
    static let rowLimit = 10

    /// Totals as the app knows them; `nil` means "not loaded yet".
    struct Counts: Codable, Equatable, Sendable {
        var reviewRequests: Int?
        var assignedMergeRequests: Int?
        var todos: Int?
        var failedPipelines: Int?
    }

    /// A merge request, issue, or todo. `state` is a short display
    /// label (MR/issue state, todo action).
    struct Item: Codable, Equatable, Identifiable, Sendable {
        let id: String
        let title: String
        let project: String
        let state: String
        let webURL: URL?
        let updatedAt: Date?
    }

    /// `status` is the raw CI status (`failed`, `running`, ...).
    struct Pipeline: Codable, Equatable, Identifiable, Sendable {
        let id: String
        let project: String
        let ref: String
        let status: String
        let webURL: URL?
        let updatedAt: Date?
    }

    let schemaVersion: Int
    /// Opaque per-account key chosen by the writer.
    let accountID: String
    /// Short human label (`@user · host`) for account pickers; added in
    /// schema 2.
    var accountLabel: String?
    var generatedAt: Date
    var counts: Counts
    var reviewRequests: [Item]
    var assignedMergeRequests: [Item]
    var issues: [Item]
    var todos: [Item]
    var pipelines: [Pipeline]

    init(
        accountID: String,
        accountLabel: String? = nil,
        generatedAt: Date,
        counts: Counts = Counts(),
        reviewRequests: [Item] = [],
        assignedMergeRequests: [Item] = [],
        issues: [Item] = [],
        todos: [Item] = [],
        pipelines: [Pipeline] = []
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.accountID = accountID
        self.accountLabel = accountLabel
        self.generatedAt = generatedAt
        self.counts = counts
        self.reviewRequests = reviewRequests
        self.assignedMergeRequests = assignedMergeRequests
        self.issues = issues
        self.todos = todos
        self.pipelines = pipelines
    }
}
