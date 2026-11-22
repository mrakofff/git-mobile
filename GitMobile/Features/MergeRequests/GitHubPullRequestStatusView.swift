import SwiftUI

/// What the pull request status card says, derived from the facts
/// GitHub reports (`mergeable_state`, check runs, reviews). GitLab's
/// "approvals required / left" counter has no GitHub equivalent, so
/// reviews are shown as they are and the required-reviews rule is only
/// visible through GitHub's own `blocked` verdict.
nonisolated struct GitHubPullRequestStatusPresentation: Equatable {
    enum Tone: Equatable {
        case good
        case warning
        case bad
        case pending
        case neutral
    }

    enum RowKind: String, Equatable {
        case merge
        case checks
        case reviews
    }

    struct Row: Identifiable, Equatable {
        let kind: RowKind
        let title: String
        let detail: String
        let tone: Tone

        var id: RowKind { kind }
    }

    let title: String
    let summary: String
    let tone: Tone
    let rows: [Row]

    init(mergeRequest: GitLabMergeRequest) {
        let info = mergeRequest.gitHub ?? GitHubPullRequestInfo()
        let checks = Self.checksRow(info.checks)
        let reviews = Self.reviewsRow(info.reviews)

        var rows: [Row] = []
        switch mergeRequest.stateKind {
        case .opened:
            let merge = Self.mergeRow(
                info.mergeableState,
                isDraft: mergeRequest.isDraft,
                targetBranch: mergeRequest.targetBranch
            )
            rows = [merge, checks, reviews]
            title = merge.title
            tone = merge.tone
        case .merged:
            title = "Merged"
            tone = .neutral
            rows = [checks, reviews]
        case .closed, .locked, .unknown:
            title = "Closed"
            tone = .neutral
            rows = [checks, reviews]
        }

        self.rows = rows
        summary = [checks, reviews]
            .map(\.title)
            .joined(separator: " · ")
    }

    private static func mergeRow(
        _ state: GitHubPullRequestInfo.MergeableState,
        isDraft: Bool,
        targetBranch: String
    ) -> Row {
        if isDraft || state == .draft {
            return Row(
                kind: .merge,
                title: "Draft",
                detail:
                    "Mark the pull request ready for review to merge it.",
                tone: .neutral
            )
        }
        switch state {
        case .clean:
            return Row(
                kind: .merge,
                title: "Ready to merge",
                detail:
                    "No conflicts with \(targetBranch) and requirements are met.",
                tone: .good
            )
        case .hasHooks:
            return Row(
                kind: .merge,
                title: "Ready to merge",
                detail:
                    "No conflicts with \(targetBranch); pre-receive hooks will run.",
                tone: .good
            )
        case .unstable:
            return Row(
                kind: .merge,
                title: "Checks not passing",
                detail:
                    "Mergeable, but some checks that are not required are failing.",
                tone: .warning
            )
        case .blocked:
            return Row(
                kind: .merge,
                title: "Merging blocked",
                detail:
                    "Branch protection requires reviews or checks before this can merge.",
                tone: .warning
            )
        case .behind:
            return Row(
                kind: .merge,
                title: "Behind \(targetBranch)",
                detail:
                    "The head branch is out of date with the base branch.",
                tone: .warning
            )
        case .dirty:
            return Row(
                kind: .merge,
                title: "Has conflicts",
                detail:
                    "The head branch conflicts with \(targetBranch).",
                tone: .bad
            )
        case .draft:
            // Handled above; kept for exhaustiveness.
            return Row(
                kind: .merge,
                title: "Draft",
                detail: "",
                tone: .neutral
            )
        case .unknown:
            return Row(
                kind: .merge,
                title: "Checking mergeability",
                detail:
                    "GitHub has not reported whether this can be merged yet.",
                tone: .pending
            )
        }
    }

    private static func checksRow(
        _ checks: GitHubPullRequestInfo.Checks?
    ) -> Row {
        guard let checks else {
            return Row(
                kind: .checks,
                title: "Checks unavailable",
                detail: "GitHub did not return the checks of the head commit.",
                tone: .neutral
            )
        }
        switch checks.verdict {
        case .none:
            return Row(
                kind: .checks,
                title: "No checks",
                detail: "No checks ran on the head commit.",
                tone: .neutral
            )
        case .failing:
            return Row(
                kind: .checks,
                title: "\(checks.failed) failing",
                detail: breakdown(checks),
                tone: .bad
            )
        case .pending:
            return Row(
                kind: .checks,
                title: "\(checks.pending) running",
                detail: breakdown(checks),
                tone: .pending
            )
        case .passing:
            return Row(
                kind: .checks,
                title: checks.passed == 1
                    ? "1 check passed"
                    : "\(checks.passed) checks passed",
                detail: breakdown(checks),
                tone: .good
            )
        }
    }

    private static func breakdown(
        _ checks: GitHubPullRequestInfo.Checks
    ) -> String {
        [
            (checks.failed, "failing"),
            (checks.pending, "running"),
            (checks.passed, "passed"),
            (checks.skipped, "skipped"),
        ]
        .filter { $0.0 > 0 }
        .map { "\($0.0) \($0.1)" }
        .joined(separator: ", ")
    }

    private static func reviewsRow(
        _ reviews: GitHubPullRequestInfo.Reviews?
    ) -> Row {
        guard let reviews else {
            return Row(
                kind: .reviews,
                title: "Reviews unavailable",
                detail: "GitHub did not return the reviews.",
                tone: .neutral
            )
        }
        var lines: [String] = []
        if !reviews.changesRequestedBy.isEmpty {
            lines.append(
                "Changes requested by "
                    + names(reviews.changesRequestedBy)
            )
        }
        if !reviews.approvedBy.isEmpty {
            lines.append(
                "Approved by " + names(reviews.approvedBy)
            )
        }
        if !reviews.requested.isEmpty {
            lines.append(
                "Waiting for " + names(reviews.requested)
            )
        }

        if !reviews.changesRequestedBy.isEmpty {
            return Row(
                kind: .reviews,
                title: "Changes requested",
                detail: lines.joined(separator: "\n"),
                tone: .bad
            )
        }
        if !reviews.approvedBy.isEmpty {
            return Row(
                kind: .reviews,
                title: reviews.approvedBy.count == 1
                    ? "1 approval"
                    : "\(reviews.approvedBy.count) approvals",
                detail: lines.joined(separator: "\n"),
                tone: .good
            )
        }
        if !reviews.requested.isEmpty {
            return Row(
                kind: .reviews,
                title: "Review requested",
                detail: lines.joined(separator: "\n"),
                tone: .pending
            )
        }
        return Row(
            kind: .reviews,
            title: "No reviews",
            detail: "Nobody has approved or requested changes.",
            tone: .neutral
        )
    }

    private static func names(
        _ users: [GitLabAPIUser]
    ) -> String {
        users.map(\.displayName).joined(separator: ", ")
    }
}

/// Compact status card of a GitHub pull request: GitHub's merge
/// verdict, check runs and reviews in one collapsible block. Shown
/// instead of GitLab's merge-readiness and approvals sections.
struct GitHubPullRequestStatusView: View {
    let mergeRequest: GitLabMergeRequest
    let openPipelines: () -> Void

    @State private var isExpanded: Bool

    init(
        mergeRequest: GitLabMergeRequest,
        openPipelines: @escaping () -> Void,
        initiallyExpanded: Bool = false
    ) {
        self.mergeRequest = mergeRequest
        self.openPipelines = openPipelines
        _isExpanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        let presentation = GitHubPullRequestStatusPresentation(
            mergeRequest: mergeRequest
        )

        DetailSection(title: "Status") {
            VStack(spacing: 0) {
                summaryControl(presentation)

                if isExpanded {
                    ForEach(presentation.rows) { row in
                        Divider()
                            .padding(.leading, 44)
                        rowView(row)
                    }
                }
            }
            .background(
                Color.appRaisedSurface,
                in: RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
            )
        }
        .accessibilityIdentifier("pullRequests.status")
    }

    private func summaryControl(
        _ presentation: GitHubPullRequestStatusPresentation
    ) -> some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 10) {
                Image(
                    systemName: presentation.tone.overallImage
                )
                .font(.appBody)
                .foregroundStyle(presentation.tone.tint)
                .frame(width: 22)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    Text(presentation.title)
                        .font(.appCallout.weight(.semibold))
                    Text(presentation.summary)
                        .font(.appCaption)
                        .foregroundStyle(.secondary)
                }
                .frame(
                    maxWidth: .infinity,
                    alignment: .leading
                )

                Image(
                    systemName: isExpanded
                        ? "chevron.up"
                        : "chevron.down"
                )
                .font(.appCaption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Pull request status, \(presentation.title)"
        )
        .accessibilityValue(
            presentation.summary
                + (isExpanded ? ", expanded" : ", collapsed")
        )
        .accessibilityHint(
            isExpanded
                ? "Collapses the status details."
                : "Expands the status details."
        )
        .accessibilityIdentifier("pullRequests.status.overall")
    }

    private func rowView(
        _ row: GitHubPullRequestStatusPresentation.Row
    ) -> some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: row.tone.rowImage)
                    .font(.appCallout)
                    .foregroundStyle(row.tone.tint)
                    .frame(width: 22)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(row.kind.heading)
                        .font(.appCaption)
                        .foregroundStyle(.secondary)
                    Text(row.title)
                        .font(.appCallout.weight(.semibold))
                    if !row.detail.isEmpty {
                        Text(row.detail)
                            .font(.appCaption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(
                    maxWidth: .infinity,
                    alignment: .leading
                )
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "\(row.kind.heading), \(row.title). \(row.detail)"
            )

            if row.kind == .checks {
                Button(action: openPipelines) {
                    Image(systemName: "arrow.right")
                        .font(.appCaption.weight(.semibold))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                .accessibilityLabel("View workflow runs")
                .accessibilityHint(
                    "Opens the workflow runs of this pull request."
                )
                .accessibilityIdentifier(
                    "pullRequests.status.openRuns"
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityIdentifier(
            "pullRequests.status." + row.kind.rawValue
        )
    }
}

private extension GitHubPullRequestStatusPresentation.RowKind {
    var heading: String {
        switch self {
        case .merge:
            "Merge"
        case .checks:
            "Checks"
        case .reviews:
            "Reviews"
        }
    }
}

private extension GitHubPullRequestStatusPresentation.Tone {
    var overallImage: String {
        switch self {
        case .good:
            "checkmark.seal.fill"
        case .warning, .bad:
            "exclamationmark.triangle.fill"
        case .pending:
            "clock.fill"
        case .neutral:
            "minus.circle.fill"
        }
    }

    var rowImage: String {
        switch self {
        case .good:
            "checkmark.circle.fill"
        case .warning, .bad:
            "exclamationmark.circle.fill"
        case .pending:
            "clock.fill"
        case .neutral:
            "minus.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .good:
            .green
        case .warning:
            .orange
        case .bad:
            .red
        case .pending:
            .blue
        case .neutral:
            .secondary
        }
    }
}
