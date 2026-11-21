import SwiftUI
import WidgetKit

@main
struct GitMobileWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NeedsAttentionWidget()
        ReviewQueueWidget()
        PipelinesWidget()
        LockScreenWidget()
        InboxControl()
        ReviewQueueControl()
        PipelineLiveActivity()
    }
}
