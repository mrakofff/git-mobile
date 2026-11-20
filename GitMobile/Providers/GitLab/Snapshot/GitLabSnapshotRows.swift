import Foundation

/// Maps the GitLab models the app already loads into snapshot rows.
/// No requests happen here: rows come from data in memory.
extension SharedSnapshot {
    static func mergeRequestRows(
        _ mergeRequests: [GitLabMergeRequest]
    ) -> [Item] {
        newest(
            mergeRequests.map {
                Item(
                    id:
                        "merge-request:\($0.projectID):\($0.iid)",
                    title: $0.title,
                    project: projectPath(
                        fromReference: $0.references.full
                    ),
                    state: $0.stateTitle,
                    webURL: $0.safeWebURL,
                    updatedAt: $0.updatedAt
                )
            },
            updatedAt: \.updatedAt
        )
    }

    static func issueRows(
        _ issues: [GitLabIssue]
    ) -> [Item] {
        newest(
            issues.map {
                Item(
                    id: "issue:\($0.projectID):\($0.iid)",
                    title: $0.title,
                    project: projectPath(
                        fromReference: $0.references.full
                    ),
                    state: $0.stateTitle,
                    webURL: $0.safeWebURL,
                    updatedAt: $0.updatedAt
                )
            },
            updatedAt: \.updatedAt
        )
    }

    static func todoRows(
        _ todos: [GitLabTodo]
    ) -> [Item] {
        newest(
            todos.map {
                Item(
                    id: "todo:\($0.id)",
                    title: $0.title,
                    project: $0.projectTitle,
                    state: $0.action.title,
                    webURL: $0.safeTargetURL,
                    updatedAt: $0.updatedAt
                )
            },
            updatedAt: \.updatedAt
        )
    }

    static func pipelineRows(
        _ pipelines: [GitLabHomePipeline]
    ) -> [Pipeline] {
        newest(
            pipelines.map {
                Pipeline(
                    id: "pipeline:\($0.id)",
                    project:
                        $0.project.nameWithNamespace
                        ?? $0.project.name,
                    ref: $0.pipeline.ref,
                    status: $0.pipeline.status.rawValue,
                    webURL: $0.pipeline.safeWebURL,
                    updatedAt: $0.updatedAt
                )
            },
            updatedAt: \.updatedAt
        )
    }

    /// GitLab ordering is not guaranteed, so sort locally.
    private static func newest<Row: Identifiable>(
        _ rows: [Row],
        updatedAt: KeyPath<Row, Date?>
    ) -> [Row]
    where Row.ID == String {
        Array(
            rows.sorted {
                let lhs = $0[keyPath: updatedAt]
                let rhs = $1[keyPath: updatedAt]
                if lhs != rhs {
                    return (lhs ?? .distantPast)
                        > (rhs ?? .distantPast)
                }
                return $0.id < $1.id
            }
            .prefix(rowLimit)
        )
    }

    /// `group/project!12` or `group/project#7` -> `group/project`.
    private static func projectPath(
        fromReference reference: String
    ) -> String {
        guard
            let marker = reference.lastIndex(where: {
                $0 == "!" || $0 == "#"
            })
        else {
            return reference
        }
        return String(reference[..<marker])
    }
}

extension GitLabAccountID {
    /// Opaque, filename-safe snapshot key (hash of host and user).
    var snapshotKey: String {
        GitLabTodoNotificationAccountKey.make(for: self)
    }
}
