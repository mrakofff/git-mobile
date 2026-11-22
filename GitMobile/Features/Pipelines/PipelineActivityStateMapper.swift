import Foundation

/// Pure mapping from a loaded pipeline and its projected stages to the
/// Live Activity's attributes and content state.
nonisolated enum PipelineActivityStateMapper {
    static func status(
        for status: GitLabCIStatus
    ) -> PipelineActivityStatus {
        switch status.rawValue {
        case "created",
             "waiting_for_resource",
             "preparing",
             "waiting_for_callback",
             "pending",
             "scheduled":
            .waiting
        case "running":
            .running
        case "canceling":
            .canceling
        case "success":
            .passed
        case "failed":
            .failed
        case "canceled":
            .canceled
        case "skipped":
            .skipped
        case "manual":
            .manual
        default:
            .unknown
        }
    }

    static func attributes(
        for pipeline: GitLabPipeline
    ) -> PipelineActivityAttributes {
        let webURL = pipeline.safeWebURL
        return PipelineActivityAttributes(
            projectPath:
                webURL.flatMap(projectPath(from:))
                ?? pipeline.projectID.map {
                    "Project #\($0)"
                }
                ?? "GitLab",
            ref: pipeline.ref,
            pipelineNumber: pipeline.iid ?? pipeline.id,
            webURL: webURL
        )
    }

    static func contentState(
        pipeline: GitLabPipeline,
        stages: [GitLabPipelineStage],
        now: Date = Date()
    ) -> PipelineActivityAttributes.ContentState {
        let status = status(for: pipeline.status)
        // Counted per job slot: earlier attempts are superseded and
        // manual jobs are optional gates, not pending work.
        let rows = stages.flatMap(\.rows).filter {
            $0.attempt != .earlier
                && $0.status.rawValue != "manual"
        }
        let finished = rows.filter { $0.status.isTerminal }.count
        let isPassed = status == .passed
        let summaries = stages.map(summary(of:))
        let maxStages =
            PipelineActivityAttributes.ContentState.maxStages

        return PipelineActivityAttributes.ContentState(
            status: status,
            stage: stageName(for: status, stages: stages),
            stages: Array(summaries.prefix(maxStages)),
            hiddenStages: max(0, summaries.count - maxStages),
            stagesDone: summaries.filter {
                $0.status == .passed || $0.status == .skipped
            }.count,
            stagesTotal: summaries.count,
            completedJobs: isPassed ? rows.count : finished,
            totalJobs: rows.count,
            startedAt: status.isActive
                ? pipeline.startedAt ?? pipeline.createdAt ?? now
                : nil,
            duration: status.isActive
                ? nil
                : pipeline.duration
        )
    }

    /// One stage reduced to a short name, an aggregate status and job
    /// counts. Earlier attempts and manual jobs do not count.
    static func summary(
        of stage: GitLabPipelineStage
    ) -> PipelineStageSummary {
        let rows = stage.rows.filter { $0.attempt != .earlier }
        let raw = Set(rows.map(\.status.rawValue))
        let done = rows.filter { $0.status.isTerminal }.count
        let counted = rows.filter {
            $0.status.rawValue != "manual"
        }.count

        let status: PipelineStageSummary.Status
        if raw.contains("failed") {
            status = .failed
        } else if raw.contains("canceled")
            || raw.contains("canceling")
        {
            status = .canceled
        } else if raw.contains("running")
            || raw.contains("preparing")
        {
            status = .running
        } else if rows.contains(where: {
            $0.status.showsWaitingIndicator
        }) {
            status = done > 0 ? .running : .pending
        } else if raw == ["manual"] {
            status = .manual
        } else if raw == ["skipped"] {
            status = .skipped
        } else {
            status = .passed
        }

        return PipelineStageSummary(
            name: shortName(stage.name),
            status: status,
            done: clamp(min(done, counted)),
            total: clamp(counted)
        )
    }

    private static func shortName(_ name: String) -> String {
        let limit = PipelineStageSummary.maxNameLength
        guard name.count > limit else {
            return name
        }
        return String(name.prefix(limit - 1)) + "…"
    }

    private static func clamp(_ value: Int) -> UInt8 {
        UInt8(clamping: value)
    }

    /// Running stage while active (first stage with unfinished work);
    /// the failed stage once the pipeline failed.
    private static func stageName(
        for status: PipelineActivityStatus,
        stages: [GitLabPipelineStage]
    ) -> String? {
        if status.isActive {
            let current = stages.first { stage in
                stage.rows.contains {
                    $0.attempt != .earlier
                        && $0.status.isActivelyChanging
                }
            }
            return current?.name
        }
        guard status == .failed else {
            return nil
        }
        return stages.first { stage in
            stage.rows.contains {
                $0.attempt != .earlier
                    && $0.status.rawValue == "failed"
            }
        }?.name
    }

    /// `https://host/group/sub/project/-/pipelines/7` ->
    /// `group/sub/project`; GitHub run URLs
    /// (`https://host/owner/repo/actions/runs/7`) -> `owner/repo`.
    static func projectPath(from webURL: URL) -> String? {
        let segments = webURL.pathComponents.filter { $0 != "/" }
        guard
            let marker = segments.firstIndex(of: "-"),
            marker > 0
        else {
            return gitHubProjectPath(from: segments)
        }
        return segments[..<marker].joined(separator: "/")
    }

    private static func gitHubProjectPath(
        from segments: [String]
    ) -> String? {
        guard
            segments.count >= 5,
            segments[2] == "actions",
            segments[3] == "runs"
        else {
            return nil
        }
        return segments[..<2].joined(separator: "/")
    }
}
