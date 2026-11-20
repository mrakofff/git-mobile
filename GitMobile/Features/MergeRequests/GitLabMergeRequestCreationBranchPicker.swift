import SwiftUI

struct GitLabMergeRequestCreationBranchPickerView:
    View
{
    let title: String
    let selectedBranch: String
    let branchesModel:
        RepositoryBranchesModel
    let select: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    var body: some View {
        NavigationStack {
            Group {
                if branchesModel.isLoadingInitial {
                    ContentStateScrollView {
                        LoadingStateView(
                            message:
                                "Loading branches"
                        )
                    }
                } else if
                    branchesModel.items.isEmpty,
                    let error =
                        branchesModel.loadError
                {
                    ContentStateScrollView {
                        RetryStateView(
                            error: error
                        ) {
                            Task {
                                await branchesModel
                                    .refresh()
                            }
                        }
                    }
                } else {
                    branchList
                }
            }
            .background(Color.appCanvas)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(
                edge: .top,
                spacing: 0
            ) {
                SearchField(
                    text: $searchText,
                    prompt: "Find a branch",
                    accessibilityIdentifier:
                        "mergeRequestCreation.branchSearch"
                )
            }
            .toolbar {
                ToolbarItem(
                    placement:
                        .cancellationAction
                ) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .task {
                await branchesModel.loadIfNeeded()
            }
        }
    }

    private var filteredBranches:
        [RepositoryBranch]
    {
        let query = searchText
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        let branches = branchesModel
            .sortedRepositoryBranches
        guard !query.isEmpty else {
            return branches
        }
        return branches.filter {
            $0.name.localizedStandardContains(
                query
            )
        }
    }

    private var branchList: some View {
        PlainList {
            ForEach(filteredBranches) { branch in
                Button {
                    select(branch.name)
                    dismiss()
                } label: {
                    HStack(spacing: 10) {
                        Image(
                            systemName:
                                "arrow.triangle.branch"
                        )
                        .foregroundStyle(
                            Color.accentColor
                        )
                        .accessibilityHidden(true)

                        VStack(
                            alignment: .leading,
                            spacing: 2
                        ) {
                            Text(branch.name)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.middle)

                            if branch.isDefault {
                                Text("Default")
                                    .font(.appCaption)
                                    .foregroundStyle(
                                        .secondary
                                    )
                            }
                        }

                        Spacer(minLength: 8)

                        if branch.name
                            == selectedBranch
                        {
                            Image(
                                systemName:
                                    "checkmark"
                            )
                            .font(.appBody.bold())
                            .foregroundStyle(
                                Color.accentColor
                            )
                            .accessibilityLabel(
                                "Selected"
                            )
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .task {
                    await branchesModel
                        .loadNextPageIfNeeded(
                            after: branch
                        )
                }
            }
        }
    }
}
