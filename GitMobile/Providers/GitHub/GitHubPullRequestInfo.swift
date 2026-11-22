import Foundation

/// What a GitHub pull request carries that the GitLab-shaped
/// `GitLabMergeRequest` has no field for: GitHub's own mergeability
/// verdict, check summary and review summary. Attached to the mapped
/// merge request as `gitHub`; `nil` on GitLab merge requests.
///
/// GitHub has no approvals counter like GitLab. Reviews are shown as
/// they are (who approved, who asked for changes, who is still
/// requested) and the "required approvals" rule stays on GitHub's
/// side, surfaced only through `mergeableState`.
nonisolated struct GitHubPullRequestInfo: Equatable, Sendable {
    /// GitHub's `mergeable_state`; never fails on a new value.
    enum MergeableState: Equatable, Sendable {
        /// Mergeable and required checks pass.
        case clean
        /// Merge conflicts with the base branch.
        case dirty
        /// Mergeable, but some non-required checks fail or run.
        case unstable
        /// Merging is blocked (required reviews or checks).
        case blocked
        /// The head branch is behind the base branch.
        case behind
        case draft
        case hasHooks
        /// `unknown`, `null` (still being computed) or a value this
        /// app does not know.
        case unknown

        init(rawValue: String?) {
            switch rawValue?.lowercased() {
            case "clean":
                self = .clean
            case "dirty":
                self = .dirty
            case "unstable":
                self = .unstable
            case "blocked":
                self = .blocked
            case "behind":
                self = .behind
            case "draft":
                self = .draft
            case "has_hooks":
                self = .hasHooks
            default:
                self = .unknown
            }
        }
    }

    /// Roll-up of check runs and legacy commit statuses on the head
    /// commit.
    struct Checks: Equatable, Sendable {
        var passed = 0
        var failed = 0
        var pending = 0
        var skipped = 0

        enum Verdict: Equatable, Sendable {
            case none
            case failing
            case pending
            case passing
        }

        var total: Int {
            passed + failed + pending + skipped
        }

        var verdict: Verdict {
            if failed > 0 {
                return .failing
            }
            if pending > 0 {
                return .pending
            }
            return total == 0 ? .none : .passing
        }

        init(
            passed: Int = 0,
            failed: Int = 0,
            pending: Int = 0,
            skipped: Int = 0
        ) {
            self.passed = passed
            self.failed = failed
            self.pending = pending
            self.skipped = skipped
        }

        init(
            checkRuns: [GitHubCheckRun],
            status: GitHubCombinedStatus?
        ) {
            for run in checkRuns {
                guard run.status == "completed" else {
                    pending += 1
                    continue
                }
                switch run.conclusion {
                case "success":
                    passed += 1
                case "neutral", "skipped":
                    skipped += 1
                case nil:
                    pending += 1
                default:
                    // failure, timed_out, cancelled, action_required,
                    // startup_failure, stale and any future value:
                    // do not claim a pass.
                    failed += 1
                }
            }
            for entry in status?.statuses ?? [] {
                switch entry.state {
                case "success":
                    passed += 1
                case "pending":
                    pending += 1
                default:
                    failed += 1
                }
            }
        }
    }

    /// Who reviewed, by the latest verdict of each reviewer.
    struct Reviews: Equatable, Sendable {
        var approvedBy: [GitLabAPIUser] = []
        var changesRequestedBy: [GitLabAPIUser] = []
        /// Requested but has not reviewed (individual users only).
        var requested: [GitLabAPIUser] = []

        init(
            approvedBy: [GitLabAPIUser] = [],
            changesRequestedBy: [GitLabAPIUser] = [],
            requested: [GitLabAPIUser] = []
        ) {
            self.approvedBy = approvedBy
            self.changesRequestedBy = changesRequestedBy
            self.requested = requested
        }

        /// Latest `APPROVED` / `CHANGES_REQUESTED` / `DISMISSED` per
        /// reviewer wins; plain comments and pending drafts do not
        /// change a verdict.
        init(
            reviews: [GitHubPullReview],
            requestedReviewers: [GitHubIssueUser]
        ) {
            var latest: [Int: GitHubPullReview] = [:]
            let ordered = reviews.enumerated().sorted {
                let lhs = $0.element.submittedAt
                let rhs = $1.element.submittedAt
                if lhs != rhs {
                    return (lhs ?? .distantPast)
                        < (rhs ?? .distantPast)
                }
                return $0.offset < $1.offset
            }
            for (_, review) in ordered {
                guard
                    let user = review.user,
                    ["APPROVED", "CHANGES_REQUESTED", "DISMISSED"]
                        .contains(review.state)
                else {
                    continue
                }
                latest[user.id] = review
            }

            let verdicts = latest.values.sorted {
                ($0.submittedAt ?? .distantPast)
                    < ($1.submittedAt ?? .distantPast)
            }
            approvedBy = verdicts
                .filter { $0.state == "APPROVED" }
                .compactMap(\.user)
                .map(GitLabAPIUser.init)
            changesRequestedBy = verdicts
                .filter { $0.state == "CHANGES_REQUESTED" }
                .compactMap(\.user)
                .map(GitLabAPIUser.init)
            requested = requestedReviewers.map(GitLabAPIUser.init)
        }

        var isEmpty: Bool {
            approvedBy.isEmpty
                && changesRequestedBy.isEmpty
                && requested.isEmpty
        }
    }

    var mergeableState: MergeableState
    /// `nil` while GitHub computes it and in list payloads.
    var mergeable: Bool?
    var mergedBy: GitLabAPIUser?
    /// Issue comments plus inline review comments; `nil` in list
    /// payloads, which carry no counters.
    var commentCount: Int?
    var commitCount: Int?
    /// `owner:branch` when the head lives in a fork.
    var forkHeadLabel: String?
    /// Detail only; `nil` when the check requests failed.
    var checks: Checks?
    var reviews: Reviews?

    init(
        mergeableState: MergeableState = .unknown,
        mergeable: Bool? = nil,
        mergedBy: GitLabAPIUser? = nil,
        commentCount: Int? = nil,
        commitCount: Int? = nil,
        forkHeadLabel: String? = nil,
        checks: Checks? = nil,
        reviews: Reviews? = nil
    ) {
        self.mergeableState = mergeableState
        self.mergeable = mergeable
        self.mergedBy = mergedBy
        self.commentCount = commentCount
        self.commitCount = commitCount
        self.forkHeadLabel = forkHeadLabel
        self.checks = checks
        self.reviews = reviews
    }
}
