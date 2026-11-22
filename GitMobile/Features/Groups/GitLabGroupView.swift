import SwiftUI

/// Read-only group page: header with a breadcrumb to the parents,
/// then the group's subgroups and projects. Rows navigate through the
/// enclosing stack's `GitLabNativeRoute` destination.
struct GitLabGroupView: View {
    let route: GitLabGroupRoute
    let accountID: GitLabAccountID
    let appSession: AppSession

    @State private var model: GitLabGroupModel

    init(
        route: GitLabGroupRoute,
        loader: any GitLabGroupLoading,
        accountID: GitLabAccountID,
        appSession: AppSession
    ) {
        self.route = route
        self.accountID = accountID
        self.appSession = appSession
        _model = State(
            initialValue: GitLabGroupModel(
                route: route,
                loader: loader
            )
        )
    }

    var body: some View {
        content
            .background(Color.appCanvas)
            .navigationTitle("Group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if
                    let destination =
                        model.group?
                        .safeWebURL
                {
                    ToolbarItem(
                        placement:
                            .topBarTrailing
                    ) {
                        ShareLink(
                            item: destination
                        ) {
                            Label(
                                "Share link",
                                systemImage:
                                    "square.and.arrow.up"
                            )
                        }
                        .accessibilityIdentifier(
                            "group.detail.share"
                        )
                    }
                }
            }
            .refreshable {
                await model.refresh()
                await handleAuthenticationFailure()
            }
            .task {
                await model.loadIfNeeded()
                await handleAuthenticationFailure()
            }
            .accessibilityIdentifier("group.detail")
    }

    @ViewBuilder
    private var content: some View {
        if let group = model.group {
            groupList(group)
        } else if case let .failed(error) = model.detail.state {
            ContentStateScrollView {
                RetryStateView(error: error) {
                    Task {
                        await model.refresh()
                        await handleAuthenticationFailure()
                    }
                }
            }
        } else {
            ScrollView {
                LoadingStateView(message: "Loading group")
                    .padding(20)
            }
        }
    }

    private func groupList(
        _ group: GitLabGroup
    ) -> some View {
        PlainList {
            GitLabGroupHeader(group: group)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(
                    .init(
                        top: 4,
                        leading: 4,
                        bottom: 4,
                        trailing: 4
                    )
                )

            subgroupsSection

            projectsSection

            if isEmpty {
                EmptyStateView(
                    title: "Nothing here yet",
                    message:
                        "This group has no subgroups or projects you can see.",
                    systemImage: "folder"
                )
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
    }

    private var isEmpty: Bool {
        model.subgroups.hasLoaded
            && model.projects.hasLoaded
            && model.subgroups.items.isEmpty
            && model.projects.items.isEmpty
            && model.subgroups.loadError == nil
            && model.projects.loadError == nil
    }

    @ViewBuilder
    private var subgroupsSection: some View {
        let subgroups = model.subgroups
        if !subgroups.items.isEmpty || subgroups.loadError != nil {
            Section("Subgroups") {
                ForEach(subgroups.items) { subgroup in
                    NavigationLink(
                        value: GitLabNativeRoute.group(
                            subgroup.route
                        )
                    ) {
                        GitLabSubgroupRow(group: subgroup)
                    }
                    .accessibilityIdentifier(
                        "group.subgroup.\(subgroup.id)"
                    )
                    .task {
                        await subgroups.loadNextPageIfNeeded(
                            after: subgroup
                        )
                        await handleAuthenticationFailure()
                    }
                }
                listFooter(
                    subgroups,
                    noun: "subgroups",
                    identifier: "group.subgroups"
                )
            }
        }
    }

    @ViewBuilder
    private var projectsSection: some View {
        let projects = model.projects
        if !projects.items.isEmpty || projects.loadError != nil {
            Section("Projects") {
                ForEach(projects.items) { project in
                    NavigationLink(
                        value: GitLabNativeRoute.project(
                            GitLabProjectRoute(
                                pathWithNamespace:
                                    project.pathWithNamespace,
                                initialProject: project
                            )
                        )
                    ) {
                        GitLabProjectRow(project: project)
                    }
                    .accessibilityIdentifier(
                        "group.project.\(project.id)"
                    )
                    .task {
                        await projects.loadNextPageIfNeeded(
                            after: project
                        )
                        await handleAuthenticationFailure()
                    }
                }
                listFooter(
                    projects,
                    noun: "projects",
                    identifier: "group.projects"
                )
            }
        }
    }

    @ViewBuilder
    private func listFooter<Item, Identity>(
        _ list: PaginatedResourceModel<Item, Identity>,
        noun: String,
        identifier: String
    ) -> some View {
        if list.isLoadingNextPage {
            HStack {
                Spacer()
                ProgressView("Loading more…")
                    .font(.appFootnote)
                Spacer()
            }
            .listRowBackground(Color.clear)
        } else if let error = list.loadError {
            InlineRetryRow(
                title: "Couldn’t load \(noun)",
                error: error,
                accessibilityIdentifier: "\(identifier).error"
            ) {
                Task {
                    if list.didFailNextPage {
                        await list.retryNextPage()
                    } else {
                        await list.refresh()
                    }
                    await handleAuthenticationFailure()
                }
            }
        }
    }

    private func handleAuthenticationFailure() async {
        guard let error = model.authenticationFailure else {
            return
        }
        await appSession.handleAuthenticationFailure(
            error,
            for: accountID
        )
    }
}

private struct GitLabGroupHeader: View {
    let group: GitLabGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 14) {
                GitLabGroupAvatar(group: group, size: 52)

                VStack(alignment: .leading, spacing: 4) {
                    Text(group.name)
                        .font(.appTitle2.bold())
                    GitLabBreadcrumbView(
                        segments:
                            GitLabNamespaceBreadcrumb.segments(
                                forGroupPath: group.fullPath,
                                fullName: group.fullName
                            )
                    )
                }
            }

            if let visibility = group.visibility {
                Label(
                    visibility.title,
                    systemImage: visibility.systemImage
                )
                .font(.appCaption.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Color.accentColor.opacity(0.12),
                    in: .capsule
                )
            }

            if let description = group.trimmedDescription {
                Text(description)
                    .font(.appSubheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("group.header")
    }
}

private struct GitLabSubgroupRow: View {
    let group: GitLabGroup

    var body: some View {
        HStack(spacing: 12) {
            GitLabGroupAvatar(group: group, size: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(group.name)
                    .font(.appBody.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let description = group.trimmedDescription {
                    Text(description)
                        .font(.appCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct GitLabGroupAvatar: View {
    let group: GitLabGroup
    let size: CGFloat

    var body: some View {
        AsyncImage(url: group.safeAvatarURL) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Text(group.avatarMark)
                .font(.appCaption.weight(.bold))
                .foregroundStyle(Color.appBrandWarm)
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
        }
        .frame(width: size, height: size)
        .background(Color.appBrandWarm.opacity(0.12))
        .clipShape(.rect(cornerRadius: size / 4))
        .overlay {
            RoundedRectangle(cornerRadius: size / 4)
                .stroke(
                    Color.secondary.opacity(0.18),
                    lineWidth: 0.5
                )
        }
        .accessibilityHidden(true)
    }
}
