import SwiftUI

nonisolated protocol MentionSearching:
    Sendable
{
    func searchProjectMembers(
        projectID: Int,
        query: String
    ) async throws(ProviderError)
        -> [GitLabProjectMember]
}

nonisolated struct LiveGitLabMentionService:
    MentionSearching,
    Sendable
{
    private let client:
        any GitLabSessionRequestSending

    init(
        client: any GitLabSessionRequestSending
    ) {
        self.client = client
    }

    @concurrent
    func searchProjectMembers(
        projectID: Int,
        query: String
    ) async throws(ProviderError)
        -> [GitLabProjectMember]
    {
        try await client.send(
            GitLabProjectMemberEndpoints
                .members(
                    projectID: projectID,
                    search: query,
                    perPage: 10
                )
        )
    }
}

private struct
    GitLabMentionServiceEnvironmentKey:
    EnvironmentKey
{
    static let defaultValue:
        any MentionSearching =
            UnavailableGitLabMentionService()
}

extension EnvironmentValues {
    var gitLabMentionService:
        any MentionSearching
    {
        get {
            self[
                GitLabMentionServiceEnvironmentKey
                    .self
            ]
        }
        set {
            self[
                GitLabMentionServiceEnvironmentKey
                    .self
            ] = newValue
        }
    }
}

nonisolated struct
    UnavailableGitLabMentionService:
    MentionSearching
{
    func searchProjectMembers(
        projectID _: Int,
        query _: String
    ) async throws(ProviderError)
        -> [GitLabProjectMember]
    {
        []
    }
}
