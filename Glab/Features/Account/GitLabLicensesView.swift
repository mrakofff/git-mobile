import SwiftUI

struct GitLabLicensesView: View {
    /// The license texts are bundled resources; keep the list in one
    /// place so adding a dependency touches a single entry.
    private struct LicenseEntry: Identifiable {
        let id: String
        let summary: String
        let resourceName: String?
    }

    private let entries: [LicenseEntry] = [
        LicenseEntry(
            id: "GitLab SVGs",
            summary: "MIT License · © GitLab Inc.",
            resourceName: "GitLabSVGs-LICENSE"
        ),
        LicenseEntry(
            id: "Lato",
            summary: "SIL Open Font License 1.1",
            resourceName: nil
        ),
        LicenseEntry(
            id: "MarkdownKit",
            summary: "Apache License 2.0 · © objecthub",
            resourceName: "MarkdownKit-LICENSE"
        ),
        LicenseEntry(
            id: "SwiftDraw",
            summary: "Zlib License · © Simon Whitty",
            resourceName: "SwiftDraw-LICENSE"
        ),
        LicenseEntry(
            id: "HighlighterSwift",
            summary: "MIT · © Tony Smith, Juan Pablo Illanes "
                + "· BSD 3-Clause · portions © Josh Goebel",
            resourceName: "HighlighterSwift-LICENCE"
        ),
        LicenseEntry(
            id: "CommandLineKit",
            summary: "BSD 3-Clause · © Matthias Zenger and contributors",
            resourceName: "CommandLineKit-LICENSE"
        ),
    ]

    var body: some View {
        GlabList {
            Section {
                ForEach(entries) { entry in
                    if let resourceName = entry.resourceName,
                       let text = licenseText(resourceName) {
                        NavigationLink {
                            licenseDetailView(entry, text: text)
                        } label: {
                            licenseRow(entry)
                        }
                    } else {
                        licenseRow(entry)
                    }
                }
            } header: {
                Text("Open-source software")
            } footer: {
                Text(
                    "\(GitLabAppBranding.appName) is built on the work of "
                        + "these open-source projects."
                )
            }
        }
        .navigationTitle("Licenses")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func licenseRow(
        _ entry: LicenseEntry
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.id)
                .font(.glabBody)

            Text(entry.summary)
                .font(.glabFootnote)
                .foregroundStyle(.secondary)
        }
    }

    private func licenseDetailView(
        _ entry: LicenseEntry,
        text: String
    ) -> some View {
        ScrollView {
            Text(text)
                .font(.glabFootnote.monospaced())
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(16)
        }
        .background(Color.glabCanvas)
        .navigationTitle(entry.id)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func licenseText(
        _ resourceName: String
    ) -> String? {
        guard let url = Bundle.main.url(
            forResource: resourceName,
            withExtension: "txt"
        ) ?? Bundle.main.url(
            forResource: resourceName,
            withExtension: "md"
        ) else {
            return nil
        }

        return try? String(contentsOf: url, encoding: .utf8)
    }
}
