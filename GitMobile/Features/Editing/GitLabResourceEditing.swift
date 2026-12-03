import Foundation

nonisolated enum GitLabResourceEditResult:
    Equatable,
    Sendable,
    CustomStringConvertible,
    CustomDebugStringConvertible
{
    case issue(GitLabIssue)
    case mergeRequest(GitLabMergeRequest)

    var snapshot: GitLabResourceEditSnapshot {
        switch self {
        case let .issue(issue):
            GitLabResourceEditSnapshot(
                issue: issue
            )
        case let .mergeRequest(mergeRequest):
            GitLabResourceEditSnapshot(
                mergeRequest: mergeRequest
            )
        }
    }

    var description: String {
        "GitLabResourceEditResult(<redacted>)"
    }

    var debugDescription: String {
        description
    }
}

nonisolated protocol ResourceEditing:
    Sendable
{
    func loadLatest(
        _ target: GitLabResourceEditTarget
    ) async throws(ProviderError)
        -> GitLabResourceEditResult

    func update(
        _ target: GitLabResourceEditTarget,
        changes: GitLabResourceEditChanges
    ) async throws(ProviderError)
        -> GitLabResourceEditResult

    func invalidateAffectedReads(
        for target: GitLabResourceEditTarget
    ) async

    func invalidateProjectLabels(
        projectID: Int
    ) async

    func loadLabelsPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectLabel
        >

    func loadMembersPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectMember
        >

    func updateMetadata(
        _ target: GitLabResourceEditTarget,
        changes: GitLabResourceMetadataChanges
    ) async throws(ProviderError)
        -> GitLabResourceEditResult

    func loadIssueMilestones(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabIssueMilestone]

    func loadIssueIterations(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabIssueIteration]

    func loadIssuePlanning(
        for issue: GitLabIssue
    ) async throws(ProviderError)
        -> GitLabIssuePlanningAvailability

    func refreshIssuePlanning(
        projectPath: String,
        issueIID: Int
    ) async throws(ProviderError)
        -> GitLabIssuePlanningAvailability

    func updateIssuePlanning(
        from baseline:
            GitLabIssuePlanningSnapshot,
        change:
            GitLabIssuePlanningChange
    ) async throws(ProviderError)
        -> GitLabIssuePlanningMutationOutcome
}

extension ResourceEditing {
    func invalidateProjectLabels(
        projectID: Int
    ) async {}

    func loadLabelsPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectLabel
        >
    {
        throw .api(.invalidResponse)
    }

    func loadMembersPage(
        projectID: Int,
        search: String?,
        after nextPageURL: URL?
    ) async throws(ProviderError)
        -> ResourcePage<
            GitLabProjectMember
        >
    {
        throw .api(.invalidResponse)
    }

    func updateMetadata(
        _ target: GitLabResourceEditTarget,
        changes: GitLabResourceMetadataChanges
    ) async throws(ProviderError)
        -> GitLabResourceEditResult
    {
        throw .api(.invalidResponse)
    }

    func loadIssueMilestones(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabIssueMilestone]
    {
        []
    }

    func loadIssueIterations(
        projectID: Int
    ) async throws(ProviderError)
        -> [GitLabIssueIteration]
    {
        []
    }

    func loadIssuePlanning(
        for issue: GitLabIssue
    ) async throws(ProviderError)
        -> GitLabIssuePlanningAvailability
    {
        .unavailable
    }

    func refreshIssuePlanning(
        projectPath: String,
        issueIID: Int
    ) async throws(ProviderError)
        -> GitLabIssuePlanningAvailability
    {
        .unavailable
    }

    func updateIssuePlanning(
        from baseline:
            GitLabIssuePlanningSnapshot,
        change:
            GitLabIssuePlanningChange
    ) async throws(ProviderError)
        -> GitLabIssuePlanningMutationOutcome
    {
        .rejected
    }
}
