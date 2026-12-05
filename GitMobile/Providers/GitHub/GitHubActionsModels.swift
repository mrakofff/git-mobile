import Foundation

// MARK: - Tolerant decoding helper

private nonisolated extension KeyedDecodingContainer {
    /// Optional field that never fails the whole payload: a wrong
    /// type or malformed value becomes `nil`.
    func lossy<Value: Decodable>(
        _ type: Value.Type,
        forKey key: Key
    ) -> Value? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}

// MARK: - Actor

/// The user behind a workflow run (`actor`).
nonisolated struct GitHubActionsActor:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let login: String
    let avatarURL: URL?
    let htmlURL: URL?

    private enum CodingKeys: String, CodingKey {
        case id
        case login
        case avatarURL = "avatar_url"
        case htmlURL = "html_url"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        login = try container.decode(
            String.self,
            forKey: .login
        )
        avatarURL = container.lossy(
            URL.self,
            forKey: .avatarURL
        )
        htmlURL = container.lossy(
            URL.self,
            forKey: .htmlURL
        )
    }

    init(
        id: Int,
        login: String,
        avatarURL: URL? = nil,
        htmlURL: URL? = nil
    ) {
        self.id = id
        self.login = login
        self.avatarURL = avatarURL
        self.htmlURL = htmlURL
    }
}

// MARK: - Workflow run

/// `GET /repos/{o}/{r}/actions/runs` item and
/// `GET /repos/{o}/{r}/actions/runs/{id}` body.
///
/// `status` and `conclusion` stay raw strings: GitHub documents
/// open sets (new values appear without a version bump), and the
/// adapter maps unknown ones to an "Unknown" CI status instead of
/// failing the page.
nonisolated struct GitHubWorkflowRun:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    /// Workflow name (`name:` in the workflow file).
    let name: String?
    /// Commit message, PR title, or the workflow's `run-name`.
    let displayTitle: String?
    let runNumber: Int?
    let runAttempt: Int?
    let event: String?
    let status: String?
    let conclusion: String?
    let headBranch: String?
    let headSHA: String
    let htmlURL: URL?
    let createdAt: Date?
    let updatedAt: Date?
    let runStartedAt: Date?
    let actor: GitHubActionsActor?
    let repositoryID: Int?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case displayTitle = "display_title"
        case runNumber = "run_number"
        case runAttempt = "run_attempt"
        case event
        case status
        case conclusion
        case headBranch = "head_branch"
        case headSHA = "head_sha"
        case htmlURL = "html_url"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case runStartedAt = "run_started_at"
        case actor
        case repository
    }

    private struct RepositoryReference: Decodable {
        let id: Int?
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        headSHA = try container.decode(
            String.self,
            forKey: .headSHA
        )
        name = container.lossy(String.self, forKey: .name)
        displayTitle = container.lossy(
            String.self,
            forKey: .displayTitle
        )
        runNumber = container.lossy(
            Int.self,
            forKey: .runNumber
        )
        runAttempt = container.lossy(
            Int.self,
            forKey: .runAttempt
        )
        event = container.lossy(String.self, forKey: .event)
        status = container.lossy(String.self, forKey: .status)
        conclusion = container.lossy(
            String.self,
            forKey: .conclusion
        )
        headBranch = container.lossy(
            String.self,
            forKey: .headBranch
        )
        htmlURL = container.lossy(URL.self, forKey: .htmlURL)
        createdAt = container.lossy(
            Date.self,
            forKey: .createdAt
        )
        updatedAt = container.lossy(
            Date.self,
            forKey: .updatedAt
        )
        runStartedAt = container.lossy(
            Date.self,
            forKey: .runStartedAt
        )
        actor = container.lossy(
            GitHubActionsActor.self,
            forKey: .actor
        )
        repositoryID = container.lossy(
            RepositoryReference.self,
            forKey: .repository
        )?.id
    }

    init(
        id: Int,
        name: String? = nil,
        displayTitle: String? = nil,
        runNumber: Int? = nil,
        runAttempt: Int? = nil,
        event: String? = nil,
        status: String?,
        conclusion: String? = nil,
        headBranch: String? = nil,
        headSHA: String,
        htmlURL: URL? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil,
        runStartedAt: Date? = nil,
        actor: GitHubActionsActor? = nil,
        repositoryID: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.displayTitle = displayTitle
        self.runNumber = runNumber
        self.runAttempt = runAttempt
        self.event = event
        self.status = status
        self.conclusion = conclusion
        self.headBranch = headBranch
        self.headSHA = headSHA
        self.htmlURL = htmlURL
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.runStartedAt = runStartedAt
        self.actor = actor
        self.repositoryID = repositoryID
    }
}

nonisolated struct GitHubWorkflowRunsResponse:
    Decodable,
    Equatable,
    Sendable
{
    let totalCount: Int?
    let runs: [GitHubWorkflowRun]

    private enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case runs = "workflow_runs"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        totalCount = container.lossy(
            Int.self,
            forKey: .totalCount
        )
        runs = try container.decode(
            [GitHubWorkflowRun].self,
            forKey: .runs
        )
    }
}

// MARK: - Workflow job

/// `GET /repos/{o}/{r}/actions/runs/{id}/jobs` item.
nonisolated struct GitHubWorkflowJob:
    Decodable,
    Equatable,
    Sendable
{
    let id: Int
    let runID: Int?
    let name: String
    let status: String?
    let conclusion: String?
    let htmlURL: URL?
    let createdAt: Date?
    let startedAt: Date?
    let completedAt: Date?
    let headBranch: String?
    let runnerName: String?
    let steps: [GitHubWorkflowJobStep]

    private enum CodingKeys: String, CodingKey {
        case id
        case runID = "run_id"
        case name
        case status
        case conclusion
        case htmlURL = "html_url"
        case createdAt = "created_at"
        case startedAt = "started_at"
        case completedAt = "completed_at"
        case headBranch = "head_branch"
        case runnerName = "runner_name"
        case steps
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        runID = container.lossy(Int.self, forKey: .runID)
        status = container.lossy(String.self, forKey: .status)
        conclusion = container.lossy(
            String.self,
            forKey: .conclusion
        )
        htmlURL = container.lossy(URL.self, forKey: .htmlURL)
        createdAt = container.lossy(
            Date.self,
            forKey: .createdAt
        )
        startedAt = container.lossy(
            Date.self,
            forKey: .startedAt
        )
        completedAt = container.lossy(
            Date.self,
            forKey: .completedAt
        )
        headBranch = container.lossy(
            String.self,
            forKey: .headBranch
        )
        runnerName = container.lossy(
            String.self,
            forKey: .runnerName
        )
        steps =
            container.lossy(
                [GitHubWorkflowJobStep].self,
                forKey: .steps
            ) ?? []
    }

    init(
        id: Int,
        runID: Int? = nil,
        name: String,
        status: String?,
        conclusion: String? = nil,
        htmlURL: URL? = nil,
        createdAt: Date? = nil,
        startedAt: Date? = nil,
        completedAt: Date? = nil,
        headBranch: String? = nil,
        runnerName: String? = nil,
        steps: [GitHubWorkflowJobStep] = []
    ) {
        self.id = id
        self.runID = runID
        self.name = name
        self.status = status
        self.conclusion = conclusion
        self.htmlURL = htmlURL
        self.createdAt = createdAt
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.headBranch = headBranch
        self.runnerName = runnerName
        self.steps = steps
    }
}

/// `steps` item of a workflow job.
nonisolated struct GitHubWorkflowJobStep:
    Decodable,
    Equatable,
    Sendable
{
    let number: Int
    let name: String
    let status: String?
    let conclusion: String?
    let startedAt: Date?
    let completedAt: Date?

    private enum CodingKeys: String, CodingKey {
        case number
        case name
        case status
        case conclusion
        case startedAt = "started_at"
        case completedAt = "completed_at"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        number = try container.decode(Int.self, forKey: .number)
        name = try container.decode(String.self, forKey: .name)
        status = container.lossy(String.self, forKey: .status)
        conclusion = container.lossy(
            String.self,
            forKey: .conclusion
        )
        startedAt = container.lossy(
            Date.self,
            forKey: .startedAt
        )
        completedAt = container.lossy(
            Date.self,
            forKey: .completedAt
        )
    }

    init(
        number: Int,
        name: String,
        status: String?,
        conclusion: String? = nil,
        startedAt: Date? = nil,
        completedAt: Date? = nil
    ) {
        self.number = number
        self.name = name
        self.status = status
        self.conclusion = conclusion
        self.startedAt = startedAt
        self.completedAt = completedAt
    }
}

nonisolated struct GitHubWorkflowJobsResponse:
    Decodable,
    Equatable,
    Sendable
{
    let totalCount: Int?
    let jobs: [GitHubWorkflowJob]

    private enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case jobs
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        totalCount = container.lossy(
            Int.self,
            forKey: .totalCount
        )
        jobs = try container.decode(
            [GitHubWorkflowJob].self,
            forKey: .jobs
        )
    }
}
