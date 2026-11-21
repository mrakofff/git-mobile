import SwiftUI

/// Subscriptions to a project's or branch's pipelines, with swipe to
/// remove. Pipelines are picked up only while the app is open.
struct PipelineSubscriptionsView: View {
    @Environment(PipelineActivityTracker.self)
    private var tracker: PipelineActivityTracker?

    var body: some View {
        List {
            Section {
                ForEach(tracker?.subscriptions ?? []) { subscription in
                    Label {
                        Text(subscription.title)
                            .lineLimit(1)
                            .truncationMode(.head)
                    } icon: {
                        Image(
                            systemName: subscription.ref == nil
                                ? "folder"
                                : "arrow.triangle.branch"
                        )
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            Task {
                                await tracker?.unsubscribe(subscription)
                            }
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                }
            } footer: {
                Text(
                    "New pipelines are picked up while Git Mobile is open. Nothing starts while it is closed."
                )
            }
        }
        .navigationTitle("Tracked pipelines")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("pipelineSubscriptions.list")
    }
}
