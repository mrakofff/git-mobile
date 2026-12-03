/**
 * Port of `GitMobile/Features/Pipelines/PipelineActivityStateMapper.swift`
 * — the status/stage reduction for Live Activity content states — plus
 * the webhook payload → content-state mappers. The reduction must stay
 * 1:1 with the Swift side; the golden fixtures under
 * fixtures/content-state/ are shared with a GitMobileTests test, and
 * fixtures/webhooks/ holds provider payloads whose expected result is
 * one of those goldens.
 */

export interface CiStatus {
  rawValue: string;
}

/** `GitLabCIStatus.showsWaitingIndicator`. */
export function showsWaitingIndicator(s: string): boolean {
  return [
    "created",
    "waiting_for_resource",
    "waiting_for_callback",
    "pending",
    "scheduled",
  ].includes(s);
}

/** `GitLabCIStatus.isActivelyChanging`. */
export function isActivelyChanging(s: string): boolean {
  return [
    "created",
    "waiting_for_resource",
    "preparing",
    "waiting_for_callback",
    "pending",
    "running",
    "canceling",
    "scheduled",
  ].includes(s);
}

/** `GitLabCIStatus.isTerminal`. */
export function isTerminal(s: string): boolean {
  return ["success", "failed", "canceled", "skipped"].includes(s);
}

/** `GitHubActionsStatusMapping.ciStatus`: GitHub status+conclusion → GitLab CI vocabulary. */
export function gitHubCiStatus(
  status: string | null | undefined,
  conclusion: string | null | undefined
): string {
  const st = (status ?? "").trim().toLowerCase();
  const cc = (conclusion ?? "").trim().toLowerCase();
  switch (st) {
    case "completed":
      return gitHubCompletedStatus(cc);
    case "in_progress":
      return "running";
    case "queued":
    case "pending":
      return "pending";
    case "requested":
      return "created";
    case "waiting":
      return "waiting_for_resource";
    case "":
      return cc ? gitHubCompletedStatus(cc) : "unknown";
    default:
      return "unknown";
  }
}

function gitHubCompletedStatus(conclusion: string): string {
  switch (conclusion) {
    case "success":
      return "success";
    case "failure":
    case "timed_out":
    case "startup_failure":
      return "failed";
    case "cancelled":
    case "stale":
      return "canceled";
    case "skipped":
    case "neutral":
      return "skipped";
    case "action_required":
      return "manual";
    default:
      return "unknown";
  }
}

export type ActivityStatus =
  | "waiting"
  | "running"
  | "canceling"
  | "passed"
  | "failed"
  | "canceled"
  | "skipped"
  | "manual"
  | "unknown";

export type StageStatus =
  | "pending" // 0
  | "running" // 1
  | "passed" // 2
  | "failed" // 3
  | "canceled" // 4
  | "manual" // 5
  | "skipped"; // 6

export const STAGE_STATUS_NUMBER: Record<StageStatus, number> = {
  pending: 0,
  running: 1,
  passed: 2,
  failed: 3,
  canceled: 4,
  manual: 5,
  skipped: 6,
};

export const MAX_STAGES = 8;
export const MAX_STAGE_NAME_LENGTH = 10;

export function activityStatus(s: CiStatus): ActivityStatus {
  switch (s.rawValue) {
    case "created":
    case "waiting_for_resource":
    case "preparing":
    case "waiting_for_callback":
    case "pending":
    case "scheduled":
      return "waiting";
    case "running":
      return "running";
    case "canceling":
      return "canceling";
    case "success":
      return "passed";
    case "failed":
      return "failed";
    case "canceled":
      return "canceled";
    case "skipped":
      return "skipped";
    case "manual":
      return "manual";
    default:
      return "unknown";
  }
}

export function isActive(status: ActivityStatus): boolean {
  return status === "waiting" || status === "running" || status === "canceling";
}

/** One stage row: a job (or trigger job) with its CI status. */
export interface StageRow {
  attempt: "only" | "latest" | "earlier";
  status: string; // raw GitLab CI vocabulary
}

export interface StageInput {
  id: string; // normalized stage name = stage id
  name: string;
  rows: StageRow[];
}

export interface StageSummary {
  name: string;
  status: StageStatus;
  done: number;
  total: number;
}

export interface ContentState {
  status: ActivityStatus;
  stage: string | null;
  stages: StageSummary[];
  hiddenStages: number;
  stagesDone: number;
  stagesTotal: number;
  completedJobs: number;
  totalJobs: number;
  /** Seconds since 2001-01-01 UTC; absent when finished. */
  startedAt?: number;
  duration?: number;
}

/** Reproduces `PipelineActivityStateMapper.summary(of:)`. */
export function stageSummary(stage: StageInput): StageSummary {
  const rows = stage.rows.filter((r) => r.attempt !== "earlier");
  const raw = new Set(rows.map((r) => r.status));
  const done = rows.filter((r) => isTerminal(r.status)).length;
  const counted = rows.filter((r) => r.status !== "manual").length;

  let status: StageStatus;
  if (raw.has("failed")) {
    status = "failed";
  } else if (raw.has("canceled") || raw.has("canceling")) {
    status = "canceled";
  } else if (raw.has("running") || raw.has("preparing")) {
    status = "running";
  } else if (rows.some((r) => showsWaitingIndicator(r.status))) {
    status = done > 0 ? "running" : "pending";
  } else if (
    rows.length > 0 &&
    rows.every((r) => r.status === "manual")
  ) {
    status = "manual";
  } else if (rows.length > 0 && rows.every((r) => r.status === "skipped")) {
    status = "skipped";
  } else {
    status = "passed";
  }

  return {
    name: shortName(stage.name),
    status,
    done: clamp(Math.min(done, counted)),
    total: clamp(counted),
  };
}

function shortName(name: string): string {
  if (name.length <= MAX_STAGE_NAME_LENGTH) return name;
  // Swift: String(name.prefix(limit - 1)) + "…" — prefix counts
  // Characters (grapheme clusters), so slice by code points.
  const chars = Array.from(name);
  return chars.slice(0, MAX_STAGE_NAME_LENGTH - 1).join("") + "…";
}

function clamp(value: number): number {
  return Math.max(0, Math.min(255, value));
}

interface PipelineInput {
  status: string; // raw CI vocabulary
  startedAt: Date | null;
  createdAt: Date | null;
  duration: number | null;
}

/** Reproduces `PipelineActivityStateMapper.contentState(...)`. */
export function contentState(
  pipeline: PipelineInput,
  stages: StageInput[],
  now: Date
): ContentState {
  const status = activityStatus({ rawValue: pipeline.status });
  const rows = stages
    .flatMap((s) => s.rows)
    .filter((r) => r.attempt !== "earlier" && r.status !== "manual");
  const finished = rows.filter((r) => isTerminal(r.status)).length;
  const isPassed = status === "passed";
  const summaries = stages.map(stageSummary);
  const hiddenStages = Math.max(0, summaries.length - MAX_STAGES);

  const active = isActive(status);
  const state: ContentState = {
    status,
    stage: stageName(status, stages),
    stages: summaries.slice(0, MAX_STAGES).map((s) => ({
      ...s,
      status: STAGE_STATUS_NUMBER[s.status] as unknown as StageStatus,
    })),
    hiddenStages,
    stagesDone: summaries.filter(
      (s) => s.status === "passed" || s.status === "skipped"
    ).length,
    stagesTotal: summaries.length,
    completedJobs: isPassed ? rows.length : finished,
    totalJobs: rows.length,
  };
  if (active) {
    const start = pipeline.startedAt ?? pipeline.createdAt ?? now;
    state.startedAt = toReferenceSeconds(start);
  } else if (pipeline.duration != null) {
    state.duration = pipeline.duration;
  }
  return state;
}

/** Swift default Date coding: seconds since the 2001-01-01 reference. */
export function toReferenceSeconds(date: Date): number {
  return (date.getTime() - Date.UTC(2001, 0, 1)) / 1000;
}

/** Reproduces `stageName(for:stages:)`. */
function stageName(
  status: ActivityStatus,
  stages: StageInput[]
): string | null {
  if (isActive(status)) {
    const current = stages.find((stage) =>
      stage.rows.some(
        (r) => r.attempt !== "earlier" && isActivelyChanging(r.status)
      )
    );
    return current ? current.name : null;
  }
  if (status !== "failed") return null;
  const failed = stages.find((stage) =>
    stage.rows.some((r) => r.attempt !== "earlier" && r.status === "failed")
  );
  return failed ? failed.name : null;
}

// ---------------------------------------------------------------------
// Webhook payloads → content state
// ---------------------------------------------------------------------

/** Active pipeline statuses; anything else ends the activity. */
const GITLAB_ACTIVE = new Set([
  "created",
  "waiting_for_resource",
  "preparing",
  "waiting_for_callback",
  "pending",
  "running",
  "canceling",
  "scheduled",
]);

export interface HookResult {
  state: ContentState;
  /** Final status reached: the caller sends `end` and drops the row. */
  terminal: boolean;
}

type Json = Record<string, unknown>;

function obj(value: unknown): Json | null {
  return typeof value === "object" && value != null && !Array.isArray(value)
    ? (value as Json)
    : null;
}

function str(value: unknown): string | null {
  return typeof value === "string" ? value : null;
}

function positiveInt(value: unknown): number | null {
  return typeof value === "number" && Number.isInteger(value) && value > 0
    ? value
    : null;
}

/**
 * ISO-8601 plus GitLab's older `2016-08-12 15:23:28 UTC` spelling.
 */
export function parseTimestamp(value: unknown): Date | null {
  if (typeof value !== "string") return null;
  const legacy =
    /^(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})(?: ?(UTC|Z|[+-]\d{2}:?\d{2}))?$/.exec(
      value.trim()
    );
  const iso = legacy
    ? `${legacy[1]}T${legacy[2]}${
        !legacy[3] || legacy[3] === "UTC" ? "Z" : legacy[3]
      }`
    : value;
  const date = new Date(iso);
  return Number.isNaN(date.getTime()) ? null : date;
}

function earliest(dates: Array<Date | null>): Date | null {
  let min: Date | null = null;
  for (const d of dates) {
    if (d && (!min || d < min)) min = d;
  }
  return min;
}

export interface GitLabPipelineHook extends HookResult {
  projectID: number;
  pipelineID: number;
}

interface GitLabJob {
  id: number;
  kind: "job" | "bridge";
  stage: string;
  name: string;
  status: string;
  startedAt: Date | null;
}

function gitlabJobs(list: unknown, kind: GitLabJob["kind"]): GitLabJob[] {
  if (!Array.isArray(list)) return [];
  const jobs: GitLabJob[] = [];
  for (const item of list) {
    const j = obj(item);
    const id = positiveInt(j?.id);
    const status = str(j?.status);
    if (!j || id == null || status == null) continue;
    jobs.push({
      id,
      kind,
      stage: str(j.stage) ?? "",
      name: str(j.name) ?? "",
      status: status.trim().toLowerCase(),
      startedAt: parseTimestamp(j.started_at),
    });
  }
  return jobs;
}

/**
 * `Pipeline Hook` (`object_kind: "pipeline"`): the whole pipeline in
 * one event. `builds[]` + `bridges[]` are the job rows; the stage
 * order is `object_attributes.stages`. Mirrors
 * `GitLabPipelineStageProjector`: stages from jobs only, a repeated
 * job name inside a stage is a re-run (highest id = latest attempt).
 * Returns null for payloads that are not a usable pipeline event.
 */
export function gitlabPipelineHook(
  payload: unknown,
  now: Date
): GitLabPipelineHook | null {
  const p = obj(payload);
  const attrs = obj(p?.object_attributes);
  if (!p || !attrs) return null;
  if (p.object_kind != null && p.object_kind !== "pipeline") return null;
  const pipelineID = positiveInt(attrs.id);
  const projectID = positiveInt(obj(p.project)?.id);
  const rawStatus = str(attrs.status);
  if (pipelineID == null || projectID == null || !rawStatus?.trim()) return null;
  const status = rawStatus.trim().toLowerCase();

  const jobs = [
    ...gitlabJobs(p.builds, "job"),
    ...gitlabJobs(p.bridges, "bridge"),
  ];
  const declared = (Array.isArray(attrs.stages) ? attrs.stages : [])
    .filter((s): s is string => typeof s === "string")
    .map(normalizeStage);

  const byStage = new Map<string, GitLabJob[]>();
  for (const job of jobs) {
    const key = normalizeStage(job.stage);
    const list = byStage.get(key) ?? [];
    list.push(job);
    byStage.set(key, list);
  }
  const minId = (key: string) =>
    Math.min(...(byStage.get(key) ?? []).map((j) => j.id));
  const rank = (key: string) => {
    const i = declared.indexOf(key);
    return i < 0 ? Number.MAX_SAFE_INTEGER : i;
  };
  const stageKeys = [...byStage.keys()].sort(
    (a, b) => rank(a) - rank(b) || minId(a) - minId(b)
  );

  const stages: StageInput[] = stageKeys.map((key) => {
    // Newest first, like the API the app reads.
    const list = [...(byStage.get(key) ?? [])].sort((a, b) => b.id - a.id);
    const counts = new Map<string, number>();
    for (const j of list) {
      const k = `${j.kind}:${j.name}`;
      counts.set(k, (counts.get(k) ?? 0) + 1);
    }
    const seen = new Map<string, number>();
    const rows = list.map((job) => {
      const k = `${job.kind}:${job.name}`;
      const occurrence = seen.get(k) ?? 0;
      seen.set(k, occurrence + 1);
      const attempt: StageRow["attempt"] =
        (counts.get(k) ?? 1) === 1
          ? "only"
          : occurrence === 0
            ? "latest"
            : "earlier";
      return { attempt, status: job.status };
    });
    return { id: key, name: list[0]?.stage ?? key, rows };
  });

  const duration =
    typeof attrs.duration === "number" && attrs.duration >= 0
      ? attrs.duration
      : null;
  const state = contentState(
    {
      status,
      // The payload has no pipeline `started_at`; the API's value is
      // the first job start.
      startedAt: earliest(jobs.map((j) => j.startedAt)),
      createdAt: parseTimestamp(attrs.created_at),
      duration,
    },
    stages,
    now
  );
  return {
    projectID,
    pipelineID,
    state,
    terminal: !GITLAB_ACTIVE.has(status),
  };
}

function normalizeStage(value: string): string {
  return value.trim().toLowerCase();
}

// GitHub ---------------------------------------------------------------

/** Run-level facts from `workflow_run` (public metadata, no secrets). */
export interface GitHubRunInfo {
  attempt: number;
  status: string;
  conclusion: string | null;
  createdAt: string | null;
  runStartedAt: string | null;
  updatedAt: string | null;
}

/** One job from `workflow_job`. */
export interface GitHubJobInfo {
  id: number;
  attempt: number;
  name: string;
  status: string;
  conclusion: string | null;
  createdAt: string | null;
  startedAt: string | null;
}

/**
 * What the relay accumulates per tracked GitHub run: `workflow_run`
 * carries no jobs and `workflow_job` carries no run status, so both
 * are merged. Lives on the activity row and dies with it.
 */
export interface HookState {
  run?: GitHubRunInfo;
  jobs: Record<string, GitHubJobInfo>;
  /** Last content state pushed; suppresses identical updates. */
  last?: ContentState;
}

export interface GitHubRunEvent {
  repo: string; // full_name
  runID: number;
  run: GitHubRunInfo;
}

export interface GitHubJobEvent {
  repo: string;
  runID: number;
  job: GitHubJobInfo;
}

function repoName(payload: Json): string | null {
  const name = str(obj(payload.repository)?.full_name);
  return name && name.includes("/") ? name : null;
}

export function parseWorkflowRun(payload: unknown): GitHubRunEvent | null {
  const p = obj(payload);
  const run = obj(p?.workflow_run);
  if (!p || !run) return null;
  const repo = repoName(p);
  const runID = positiveInt(run.id);
  const status = str(run.status);
  if (!repo || runID == null || status == null) return null;
  return {
    repo,
    runID,
    run: {
      attempt: positiveInt(run.run_attempt) ?? 1,
      status,
      conclusion: str(run.conclusion),
      createdAt: str(run.created_at),
      runStartedAt: str(run.run_started_at),
      updatedAt: str(run.updated_at),
    },
  };
}

export function parseWorkflowJob(payload: unknown): GitHubJobEvent | null {
  const p = obj(payload);
  const job = obj(p?.workflow_job);
  if (!p || !job) return null;
  const repo = repoName(p);
  const id = positiveInt(job.id);
  const runID = positiveInt(job.run_id);
  const status = str(job.status);
  if (!repo || id == null || runID == null || status == null) return null;
  return {
    repo,
    runID,
    job: {
      id,
      attempt: positiveInt(job.run_attempt) ?? 1,
      name: str(job.name) ?? "",
      status,
      conclusion: str(job.conclusion),
      createdAt: str(job.created_at),
      startedAt: str(job.started_at),
    },
  };
}

/** Events can arrive out of order; a status never moves backwards. */
function progress(status: string): number {
  switch (status) {
    case "completed":
      return 2;
    case "in_progress":
      return 1;
    default:
      return 0;
  }
}

/** Bound on accumulated jobs per run (big matrices stay far below). */
const MAX_TRACKED_JOBS = 500;

export function emptyHookState(): HookState {
  return { jobs: {} };
}

export function applyWorkflowRun(
  state: HookState,
  run: GitHubRunInfo
): HookState {
  const old = state.run;
  if (
    old &&
    (run.attempt < old.attempt ||
      (run.attempt === old.attempt &&
        progress(run.status) < progress(old.status)))
  ) {
    return state;
  }
  return { ...state, run };
}

export function applyWorkflowJob(
  state: HookState,
  job: GitHubJobInfo
): HookState {
  const old = state.jobs[String(job.id)];
  if (old && progress(job.status) < progress(old.status)) return state;
  if (!old && Object.keys(state.jobs).length >= MAX_TRACKED_JOBS) return state;
  return { ...state, jobs: { ...state.jobs, [String(job.id)]: job } };
}

/**
 * Content state for a GitHub run from the accumulated run + jobs.
 * Matches the app's GitHub adapter: one synthetic "Jobs" stage
 * (`gitHubStageName`), latest attempt only, run start =
 * `run_started_at ?? created_at`, duration = `updated_at - start` once
 * finished. Without a `workflow_run` event yet the run counts as
 * running and the start falls back to the earliest job timestamp, then
 * `registeredAt`.
 */
export function githubRunState(
  state: HookState,
  registeredAt: Date,
  now: Date
): HookResult | null {
  const all = Object.values(state.jobs);
  if (!state.run && all.length === 0) return null;
  const attempt = Math.max(state.run?.attempt ?? 1, ...all.map((j) => j.attempt));
  const jobs = all
    .filter((j) => j.attempt === attempt)
    .sort((a, b) => a.id - b.id);

  const status = state.run
    ? gitHubCiStatus(state.run.status, state.run.conclusion)
    : "running";
  const terminal = state.run != null && !isActivelyChanging(status);

  const runCreated = parseTimestamp(state.run?.createdAt);
  const startedAt =
    parseTimestamp(state.run?.runStartedAt) ??
    runCreated ??
    earliest(jobs.map((j) => parseTimestamp(j.startedAt))) ??
    earliest(jobs.map((j) => parseTimestamp(j.createdAt)));
  const updatedAt = parseTimestamp(state.run?.updatedAt);
  const duration =
    terminal && startedAt && updatedAt && updatedAt >= startedAt
      ? (updatedAt.getTime() - startedAt.getTime()) / 1000
      : null;

  const stages: StageInput[] =
    jobs.length === 0
      ? []
      : [
          {
            id: "jobs",
            name: "Jobs",
            rows: jobs.map((j) => ({
              attempt: "only" as const,
              status: gitHubCiStatus(j.status, j.conclusion),
            })),
          },
        ];

  return {
    state: contentState(
      {
        status,
        startedAt,
        createdAt: runCreated ?? registeredAt,
        duration,
      },
      stages,
      now
    ),
    terminal,
  };
}
