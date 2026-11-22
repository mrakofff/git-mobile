import SwiftUI

struct InlineRetryRow: View {
    let title: String
    let presentation: GitLabRecoveryPresentation
    let accessibilityIdentifier: String
    let retry: () -> Void

    init(
        title: String,
        error: ProviderError,
        accessibilityIdentifier: String,
        retry: @escaping () -> Void
    ) {
        self.title = title
        presentation = GitLabRecoveryPresentation(
            error: error
        )
        self.accessibilityIdentifier =
            accessibilityIdentifier
        self.retry = retry
    }

    var body: some View {
        RetryControl(
            availability:
                presentation.retryAvailability,
            action: retry
        ) {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.appCallout.weight(.semibold))
                    Text(presentation.message)
                        .font(.appCaption)
                }
                .frame(
                    maxWidth: .infinity,
                    alignment: .leading
                )
            } icon: {
                Image(
                    systemName: presentation.systemImage
                )
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.red)
        .listRowBackground(Color.red.opacity(0.1))
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

struct LabelPill: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.appCaption2.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(Color.accentColor)
            .background(
                Color.accentColor.opacity(0.12),
                in: .capsule
            )
    }
}

struct APIUserRow: View {
    let user: GitLabAPIUser
    let role: String

    @Environment(\.gitLabNativeNavigationAction)
    private var nativeNavigation

    var body: some View {
        Button {
            nativeNavigation(
                .user(
                    GitLabUserRoute(user: user)
                )
            )
        } label: {
            HStack(spacing: 12) {
                GitLabUserAvatar(
                    user: user.summary,
                    size: 34
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(role)
                        .font(.appCaption)
                        .foregroundStyle(.secondary)
                    Text(user.displayName)
                        .font(.appBody.weight(.medium))
                        .foregroundStyle(.primary)
                    Text("@\(user.username)")
                        .font(.appCaption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(
            "Opens \(user.displayName)’s profile."
        )
    }
}

struct DetailSection<Content: View>: View {
    let title: String
    let content: Content

    init(
        title: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.appHeadline)

            content
                .frame(
                    maxWidth: .infinity,
                    alignment: .leading
                )
        }
    }
}

struct ProjectBreadcrumbButton:
    View
{
    let reference: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(reference)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Image(
                    systemName:
                        "chevron.right"
                )
                .font(.appCaption.bold())
                .foregroundStyle(.tertiary)
            }
            .font(
                .appSubheadline
                    .weight(.medium)
            )
            .foregroundStyle(.secondary)
            .frame(
                maxWidth: .infinity,
                alignment: .leading
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "Open project for \(reference)"
        )
        .accessibilityHint(
            "Shows the project overview"
        )
    }
}

struct DetailScrollContent<Content: View>: View {
    let bottomPadding: CGFloat
    let content: Content

    init(
        bottomPadding: CGFloat = 0,
        @ViewBuilder content: () -> Content
    ) {
        self.bottomPadding = bottomPadding
        self.content = content()
    }

    var body: some View {
        VStack(
            alignment: .leading,
            spacing: 22
        ) {
            content
        }
        .padding(20)
        .padding(.bottom, bottomPadding)
    }
}

struct GitLabOpenInGitLabLink: View {
    let destination: URL
    let accessibilityIdentifier: String

    var body: some View {
        HStack {
            Spacer(minLength: 0)

            GitLabOpenInGitLabControl(
                destination: destination,
                accessibilityIdentifier:
                    accessibilityIdentifier
            )
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }
}

struct GitLabOpenInGitLabControl: View {
    let destination: URL
    let accessibilityIdentifier: String

    var body: some View {
        Link(destination: destination) {
            HStack(spacing: 8) {
                Text("Open in")
                    .font(
                        .appSubheadline
                            .weight(.semibold)
                    )

                GitLabLogoMark()
            }
            .padding(.horizontal, 2)
        }
        .buttonStyle(.glass)
        .controlSize(.regular)
        .dynamicTypeSize(
            ...DynamicTypeSize.accessibility1
        )
        .accessibilityLabel("Open in GitLab")
        .accessibilityIdentifier(
                accessibilityIdentifier
        )
    }
}

struct GitLabResourceDetailToolbarActions:
    ToolbarContent
{
    @Environment(\.openURL)
    private var openURL
    @Environment(\.providerManifest)
    private var providerManifest

    let destination: URL?
    /// System share for the resource link; hidden while `nil`.
    var shareDestination: URL?
    let openInGitLabAccessibilityIdentifier:
        String
    let isReady: Bool
    /// `false` hides the edit menu and the comment button for
    /// providers that do not serve writes for this resource.
    var showsWriteActions = true
    let canEdit: Bool
    let canComment: Bool
    let edit: () -> Void
    let editMetadata: () -> Void
    let stateEvent:
        GitLabResourceStateEvent?
    let changeState:
        (GitLabResourceStateEvent) -> Void
    let addComment: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup(
            placement: .topBarTrailing
        ) {
            Button {
                guard let destination else {
                    return
                }
                openURL(destination)
            } label: {
                ProviderLogoMark(manifest: providerManifest)
            }
            .disabled(destination == nil)
            .accessibilityLabel(
                "Open in \(providerManifest.displayName)"
            )
            .accessibilityIdentifier(
                openInGitLabAccessibilityIdentifier
            )

            if let shareDestination {
                ShareLink(item: shareDestination) {
                    Label(
                        "Share link",
                        systemImage:
                            "square.and.arrow.up"
                    )
                }
                .accessibilityIdentifier(
                    "resource.share"
                )
            }

            if showsWriteActions {
                Menu {
                    Button {
                        edit()
                    } label: {
                        Label(
                            "Title & description",
                            systemImage:
                                "doc.text"
                        )
                    }

                    Button {
                        editMetadata()
                    } label: {
                        Label(
                            "Labels & people",
                            systemImage:
                                "person.2"
                        )
                    }

                    if let stateEvent {
                        Divider()

                        Button(
                            role:
                                stateEvent == .close
                                ? .destructive
                                : nil
                        ) {
                            changeState(
                                stateEvent
                            )
                        } label: {
                            Label(
                                stateEvent == .close
                                    ? "Close"
                                    : "Reopen",
                                systemImage:
                                    stateEvent == .close
                                    ? "xmark.circle"
                                    : "arrow.uturn.backward.circle"
                            )
                        }
                    }
                } label: {
                    Label(
                        "Edit",
                        systemImage: "pencil"
                    )
                }
                .disabled(!canEdit)
                .accessibilityIdentifier(
                    "resource.edit"
                )
                .accessibilityHint(
                    !isReady
                        ? "Available when the details finish loading."
                        : canEdit
                        ? "Shows compact editing actions."
                        : "Wait for the current task update to finish."
                )

                Button {
                    addComment()
                } label: {
                    Label(
                        "Add comment",
                        systemImage:
                            "square.and.pencil"
                    )
                }
                .accessibilityIdentifier(
                    "discussion.addComment"
                )
                .disabled(!isReady)
                .accessibilityHint(
                    !isReady
                        ? "Available when the details finish loading."
                        : canComment
                        ? "Opens a Markdown comment editor."
                        : "Explains why commenting is unavailable."
                )
            }
        }
    }
}

struct GitLabLogoMark: View {
    var body: some View {
        Image("GitLabLogo")
            .resizable()
            .scaledToFit()
            .frame(
                width: 26,
                height: 26
            )
            .accessibilityHidden(true)
    }
}
