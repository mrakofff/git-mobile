import SwiftUI
import SafariServices

/// In-app browser presented as a sheet, keeping the user inside the
/// app's UI instead of bouncing to the external Safari app.
struct GitLabInAppSafariScene: View {
    let url: URL

    var body: some View {
        InAppSafariView(url: url)
            .ignoresSafeArea(edges: .bottom)
            .presentationDragIndicator(.visible)
    }
}

struct InAppSafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(
        context: Context
    ) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.dismissButtonStyle = .done
        return controller
    }

    func updateUIViewController(
        _ uiViewController: SFSafariViewController,
        context: Context
    ) {}
}
