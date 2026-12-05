/**
 * The live-events envelope: every accepted, verified webhook delivery
 * is reduced to one stored `RelayEvent` (the `events` table) without a
 * Git token and without any network call to the Git host — the brief
 * comes straight from the payload the host already sent.
 */
import { parseTimestamp, parseWorkflowJob, parseWorkflowRun } from "./mapper.js";

export type EventKind =
  | "pipeline"
  | "job"
  | "merge_request"
  | "issue"
  | "note"
  | "push"
  | "release"
  | "deployment"
  | "check_run";

export const EVENT_KINDS: readonly EventKind[] = [
  "pipeline",
  "job",
  "merge_request",
  "issue",
  "note",
  "push",
  "release",
  "deployment",
  "check_run",
];

/** The event envelope (stored as one JSONB cell): `id` is a monotonic
 * per-install counter assigned by the store on append (SSE
 * Last-Event-ID), kept out of this type on purpose — reducers build a
 * headless event, the store stamps it. */
export interface EventEnvelope {
  kind: EventKind;
  provider: "gitlab" | "github";
  /** Project the event belongs to, same key shape as the fanout
   * subscriptions (`gitlab:7`, `github:acme/web`). */
  project: string;
  entity: { id: number; iid?: number; ref?: string };
  action: string;
  occurredAt: string; // ISO-8601
  brief: {
    title?: string;
    actor?: string;
    status?: string;
    url?: string;
  };
}

/**
 * The whole brief must stay under 256 serialized characters; the
 * status is provider vocabulary (≤30), the rest is clamped and the
 * fields are dropped in size order should everything still overflow.
 */
const BRIEF_CAP = 256;
const TITLE_MAX = 120;
const ACTOR_MAX = 60;
const URL_MAX = 90;

function clamp(value: string, max: number): string {
  if (value.length <= max) return value;
  return Array.from(value).slice(0, max - 1).join("") + "…";
}

/** Serializes under the cap or no-op: used by the reducers. */
export function clampBrief(
  brief: Pick<EventEnvelope, "brief">["brief"]
): EventEnvelope["brief"] {
  const out: EventEnvelope["brief"] = {};
  if (brief.title) out.title = clamp(brief.title, TITLE_MAX);
  if (brief.actor) out.actor = clamp(brief.actor, ACTOR_MAX);
  if (brief.status) out.status = clamp(brief.status, 30);
  if (brief.url) out.url = clamp(brief.url, URL_MAX);
  let json = JSON.stringify(out);
  for (const key of ["url", "actor", "title", "status"] as const) {
    if (json.length <= BRIEF_CAP) break;
    delete out[key];
    json = JSON.stringify(out);
  }
  return out;
}

/* ------------------------------ GitLab ------------------------------- */

interface GitLabPayload {
  object_kind?: unknown;
  object_attributes?: {
    id?: unknown;
    status?: unknown;
    ref?: unknown;
    url?: unknown;
    updated_at?: unknown;
    created_at?: unknown;
  };
  project?: { id?: unknown };
  user?: { name?: unknown; username?: unknown };
}

/** GitLab `Pipeline Hook` → one `pipeline` event; null when the payload
 * is not a usable pipeline event (same gate as `gitlabPipelineHook`). */
export function gitlabPipelineEvent(
  payload: unknown,
  now: Date
): EventEnvelope | null {
  const p = payload as GitLabPayload | null;
  if (typeof p !== "object" || p == null) return null;
  if (p.object_kind != null && p.object_kind !== "pipeline") return null;
  const attrs = p.object_attributes;
  const projectID = typeof p.project?.id === "number" && Number.isInteger(p.project.id) && p.project.id > 0
    ? p.project.id
    : null;
  const pipelineID = typeof attrs?.id === "number" && Number.isInteger(attrs.id) && attrs.id > 0
    ? attrs.id
    : null;
  const status = typeof attrs?.status === "string" ? attrs.status.trim().toLowerCase() : null;
  if (!projectID || !pipelineID || !status) return null;
  const ref = typeof attrs?.ref === "string" ? attrs.ref : undefined;
  const occurredAt =
    parseTimestamp(attrs?.updated_at) ?? parseTimestamp(attrs?.created_at) ?? now;
  const actor =
    typeof p.user?.name === "string" && p.user.name
      ? p.user.name
      : typeof p.user?.username === "string" && p.user.username
        ? p.user.username
        : undefined;
  return {
    kind: "pipeline",
    provider: "gitlab",
    project: `gitlab:${projectID}`,
    entity: { id: pipelineID, ...(ref != null ? { ref } : {}) },
    action: status,
    occurredAt: occurredAt.toISOString(),
    brief: clampBrief({
      status,
      actor,
      url: typeof attrs?.url === "string" && attrs.url ? attrs.url : undefined,
    }),
  };
}

/* ------------------------------ GitHub ------------------------------- */

/** GitHub `repository.full_name` lowercased, the fanout project key —
 * the same `targetKey` shape the subscriptions store (`github:acme/web`). */
function githubProject(payload: unknown): string | null {
  const name = (payload as { repository?: { full_name?: unknown } } | null)
    ?.repository?.full_name;
  return typeof name === "string" && name.includes("/")
    ? `github:${name.toLowerCase()}`
    : null;
}

/** GitHub `workflow_run` → one `pipeline` event. */
export function githubRunEvent(
  payload: unknown,
  now: Date
): EventEnvelope | null {
  const event = parseWorkflowRun(payload);
  if (!event) return null;
  const project = githubProject(payload);
  if (!project) return null;
  const occurredAt =
    parseTimestamp(event.run.updatedAt) ??
    parseTimestamp(event.run.createdAt) ??
    now;
  const sender = (payload as { sender?: { login?: unknown } } | null)?.sender;
  const headBranch = (
    payload as { workflow_run?: { head_branch?: unknown } } | null
  )?.workflow_run?.head_branch;
  return {
    kind: "pipeline",
    provider: "github",
    project,
    entity: {
      id: event.runID,
      ...(typeof headBranch === "string" && headBranch
        ? { ref: headBranch }
        : {}),
    },
    action: event.run.status,
    occurredAt: occurredAt.toISOString(),
    brief: clampBrief({
      actor: typeof sender?.login === "string" && sender.login ? sender.login : undefined,
      status: event.run.conclusion ?? event.run.status,
    }),
  };
}

/** GitHub `workflow_job` → one `job` event (`entity.iid` = run id). */
export function githubJobEvent(
  payload: unknown,
  now: Date
): EventEnvelope | null {
  const event = parseWorkflowJob(payload);
  if (!event) return null;
  const project = githubProject(payload);
  if (!project) return null;
  const occurredAt =
    parseTimestamp(event.job.startedAt) ??
    parseTimestamp(event.job.createdAt) ??
    now;
  const sender = (payload as { sender?: { login?: unknown } } | null)?.sender;
  return {
    kind: "job",
    provider: "github",
    project,
    entity: { id: event.job.id, iid: event.runID },
    action: event.job.status,
    occurredAt: occurredAt.toISOString(),
    brief: clampBrief({
      title: event.job.name || undefined,
      actor: typeof sender?.login === "string" && sender.login ? sender.login : undefined,
      status: event.job.conclusion ?? event.job.status,
    }),
  };
}
