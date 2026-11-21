import AppIntents
import SwiftUI
import WidgetKit

/// Control Center controls. They only open the app; the Pro gate is
/// applied by the app when it receives the link (no paywall bypass, no
/// entitlement state to keep in sync with the control).
struct InboxControl: ControlWidget {
    static let kind = "GitMobile.InboxControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(
                action: OpenURLIntent(SharedAppAction.inbox.url)
            ) {
                Label("Inbox", systemImage: "tray.fill")
            }
        }
        .displayName("Inbox")
        .description("Open your Git Mobile inbox.")
    }
}

struct ReviewQueueControl: ControlWidget {
    static let kind = "GitMobile.ReviewQueueControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(
                action: OpenURLIntent(SharedAppAction.reviewQueue.url)
            ) {
                Label("Review queue", systemImage: "eye")
            }
        }
        .displayName("Review queue")
        .description("Open the merge requests waiting for your review.")
    }
}
