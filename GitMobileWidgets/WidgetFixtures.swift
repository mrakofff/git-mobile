import Foundation

/// Sample data for the widget gallery, placeholders, and previews.
enum WidgetFixtures {
    private static var reference: Date { .now }

    static var snapshot: SharedSnapshot { SharedSnapshot(
        accountID: "preview",
        accountLabel: "@dev · gitlab.com",
        generatedAt: reference,
        counts: .init(
            reviewRequests: 4,
            assignedMergeRequests: 7,
            todos: 12,
            failedPipelines: 1
        ),
        reviewRequests: [
            mergeRequest(1, "Fix flaky pipeline cache key", "platform/ci", "Opened"),
            mergeRequest(2, "Add widget timeline reload", "mobile/app", "Opened"),
            mergeRequest(3, "Bump swift-markdownkit to 1.4.2", "mobile/app", "Opened"),
            mergeRequest(4, "Refactor deep link account matching", "mobile/core", "Opened"),
        ],
        pipelines: [
            pipeline(1, "mobile/app", "main", "failed"),
            pipeline(2, "platform/ci", "feature/cache", "running"),
            pipeline(3, "mobile/core", "main", "success"),
            pipeline(4, "mobile/app", "release/1.2", "success"),
        ]
    ) }

    /// Loaded, but nothing is waiting.
    static var empty: SharedSnapshot { SharedSnapshot(
        accountID: "preview",
        accountLabel: "@dev · gitlab.com",
        generatedAt: reference,
        counts: .init(
            reviewRequests: 0,
            assignedMergeRequests: 0,
            todos: 0,
            failedPipelines: 0
        )
    ) }

    private static func mergeRequest(
        _ number: Int,
        _ title: String,
        _ project: String,
        _ state: String
    ) -> SharedSnapshot.Item {
        SharedSnapshot.Item(
            id: "merge-request:\(number)",
            title: title,
            project: project,
            state: state,
            webURL: URL(
                string: "https://gitlab.com/\(project)/-/merge_requests/\(number)"
            ),
            updatedAt: reference.addingTimeInterval(
                -Double(number) * 1_800
            )
        )
    }

    private static func pipeline(
        _ number: Int,
        _ project: String,
        _ ref: String,
        _ status: String
    ) -> SharedSnapshot.Pipeline {
        SharedSnapshot.Pipeline(
            id: "pipeline:\(number)",
            project: project,
            ref: ref,
            status: status,
            webURL: URL(
                string: "https://gitlab.com/\(project)/-/pipelines/\(number)"
            ),
            updatedAt: reference.addingTimeInterval(
                -Double(number) * 900
            )
        )
    }
}
