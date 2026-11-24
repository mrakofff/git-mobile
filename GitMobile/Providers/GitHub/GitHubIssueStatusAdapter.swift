import Foundation

/// GitHub has no custom issue statuses: the status picker offers the two
/// states, and the change is a `PATCH` of `state` plus `state_reason`.
nonisolated enum GitHubIssueStateStatus {
    static let open = GitLabIssueWorkItemStatus(
        id: "open",
        name: "Open",
        description: nil,
        iconName: nil,
        color: nil,
        position: 0,
        category: .toDo
    )

    static let closed = GitLabIssueWorkItemStatus(
        id: "closed",
        name: "Closed",
        description: nil,
        iconName: nil,
        color: nil,
        position: 1,
        category: .done
    )
}

nonisolated struct GitHubIssueStatusAdapter<
    Transport: GitLabHTTPTransport
>:
    GitLabIssueStatusServing,
    Sendable
{
    private let client: GitHubRESTClient<Transport>
    private let resolver: GitHubRepositoryPathResolver<Transport>

    init(
        client: GitHubRESTClient<Transport>,
        resolver: GitHubRepositoryPathResolver<Transport>
    ) {
        self.client = client
        self.resolver = resolver
    }

    @concurrent
    func loadStatus(
        at route: GitLabIssueRoute
    ) async throws(ProviderError)
        -> GitLabIssueStatusAvailability
    {
        let fullPath = try await resolver.resolve(
            repositoryID: route.projectID
        )
        return try await refreshStatus(
            projectPath: fullPath,
            issueIID: route.issueIID
        )
    }

    @concurrent
    func refreshStatus(
        projectPath: String,
        issueIID: Int
    ) async throws(ProviderError)
        -> GitLabIssueStatusAvailability
    {
        let issue: GitHubIssue = try await client.getJSON(
            path: gitHubRepositoryAPIPath(projectPath)
                + "/issues/\(issueIID)"
        )
        guard !issue.isPullRequest else {
            return .unavailable
        }
        return .supported(
            Self.snapshot(for: issue, projectPath: projectPath)
        )
    }

    @concurrent
    func updateStatus(
        from baseline:
            GitLabIssueStatusSnapshot,
        to selectedStatus:
            GitLabIssueWorkItemStatus
    ) async throws(ProviderError)
        -> GitLabIssueStatusMutationOutcome
    {
        guard
            baseline.canUpdate,
            baseline.currentStatus?.id != selectedStatus.id,
            baseline.allowedStatuses.contains(selectedStatus)
        else {
            return .rejected
        }

        let isClosing = selectedStatus == GitHubIssueStateStatus.closed
        let body = isClosing
            ? GitHubIssueUpdateBody(
                state: "closed",
                stateReason: "completed"
            )
            : GitHubIssueUpdateBody(
                state: "open",
                stateReason: "reopened"
            )
        let issue: GitHubIssue = try await client.sendJSON(
            .patch,
            path: gitHubRepositoryAPIPath(baseline.projectPath)
                + "/issues/\(baseline.issueIID)",
            body: body
        )
        guard issue.state == body.state else {
            return .deliveryUnknown
        }
        return .updated(
            GitLabIssueStatusUpdateResult(
                workItemID: baseline.workItemID,
                issueIID: baseline.issueIID,
                state: isClosing ? .closed : .open,
                updatedAt: issue.updatedAt,
                lockVersion: baseline.lockVersion,
                status: selectedStatus
            )
        )
    }

    private static func snapshot(
        for issue: GitHubIssue,
        projectPath: String
    ) -> GitLabIssueStatusSnapshot {
        let isClosed = issue.state == "closed"
        return GitLabIssueStatusSnapshot(
            projectPath: projectPath,
            workItemID: String(issue.id),
            issueIID: issue.number,
            state: isClosed ? .closed : .open,
            updatedAt: issue.updatedAt,
            lockVersion: 0,
            currentStatus: isClosed
                ? GitHubIssueStateStatus.closed
                : GitHubIssueStateStatus.open,
            allowedStatuses: [
                GitHubIssueStateStatus.open,
                GitHubIssueStateStatus.closed,
            ],
            canUpdate: true
        )
    }
}
