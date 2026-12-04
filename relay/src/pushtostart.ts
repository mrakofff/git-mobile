/**
 * Push-to-start: matching incoming webhook payloads against the
 * subscriptions an install synced with its push-to-start token, and
 * building the `start` payload that boots a brand-new Live Activity on
 * the lock screen. Nothing here stores or touches a Git credential: a
 * subscription is provider, project identifiers and an optional ref.
 */
import {
  gitlabPipelineHook,
  isActivelyChanging,
  type ContentState,
} from "./mapper.js";
import type { StartPushMessage } from "./apns.js";
import type { PushToStartSubscription, StartTokenRecord } from "./store.js";

/** Bundle-relative type name of the activity's static attributes. */
export const ATTRIBUTES_TYPE =
  "PipelineActivityAttributes";

/** Events that mean "a pipeline just appeared"; anything else is ignored. */
export const START_EVENTS = new Set(["requested", "in_progress"]);

/**
 * The static attributes of the activity a start push creates,built from
 * the payload and the subscription (project path and pipeline number
 * come from GitLab's own fields; GitHub fills the run display name).
 */
export function makeStartMessage(
  subscription: PushToStartSubscription,
  startedKey: string,
  pipelineID: number,
  attributes: StartActivityAttributes,
  contentState: ContentState,
  record: StartTokenRecord,
  now: Date
): StartPushMessage {
  void subscription;
  return {
    environment: record.environment,
    pushToken: record.pushToken,
    attributesType: ATTRIBUTES_TYPE,
    attributes: encodeStartAttributes(attributes),
    contentState,
    priority: 10,
    now,
  };
}

interface GitLabStart {
  projectID: number;
  pipelineID: number;
  ref: string | null;
  status: string;
  state: ContentState;
}

/**
 * The GitLab Pipeline Hook payload reduced to what a start needs.
 * The full stage projection `gitlabPipelineHook` builds is unnecessary
 * here (a starting pipeline usually has no finished jobs), but reusing
 * it keeps the content-state reduction identical to the update path.
 */
export function gitlabStart(
  payload: unknown,
  now: Date
): GitLabStart | null {
  const hook = gitlabPipelineHook(payload, now);
  if (!hook) return null;
  const attrs = (payload as { object_attributes?: { ref?: unknown } })
    .object_attributes;
  return {
    projectID: hook.projectID,
    pipelineID: hook.pipelineID,
    ref: typeof attrs?.ref === "string" ? attrs.ref : null,
    status: hook.state.status,
    // A first event already carrying a terminal status never starts a
    // card — the caller checks `isStarting`.
    state: hook.state,
  };
}

/** Only pipelines that are actually changing start a card. */
export function isStarting(status: string): boolean {
  return status !== "manual" && isActivelyChanging(status);
}

interface GitHubStart {
  repo: string;
  runID: number;
  branch: string | null;
  action: string;
  run: {
    id: number;
    name: string | null;
    event: string | null;
    status: string;
    conclusion: string | null;
    createdAt: string | null;
    runStartedAt: string | null;
    updatedAt: string | null;
  };
  repository: {
    id: number | null;
    fullName: string;
  };
}

/**
 * The static attributes of the activity a start push creates. Mirrors
 * `PipelineActivityAttributes`; the GitHub start path fills the web
 * URL last (a GitLab payload carries the full URL directly).
 */
export interface StartActivityAttributes {
  projectPath: string;
  ref: string;
  pipelineNumber: number;
  webURL: string | null;
}

/** Wire form of the start payload's `attributes` (see CONTRACT.md). */
export function encodeStartAttributes(
  attributes: StartActivityAttributes
): Record<string, unknown> {
  const out: Record<string, unknown> = {
    projectPath: attributes.projectPath,
    ref: attributes.ref,
    pipelineNumber: attributes.pipelineNumber,
  };
  if (attributes.webURL != null) out.webURL = attributes.webURL;
  return out;
}

/** The `workflow_run` fields the start attributes carry (public metadata). */
export function parseGitHubRun(payload: unknown): GitHubStart | null {
  if (typeof payload !== "object" || payload == null) return null;
  const p = payload as {
    action?: unknown;
    workflow_run?: Record<string, unknown>;
    repository?: Record<string, unknown>;
  };
  const run = p.workflow_run;
  const fullName = p.repository?.full_name;
  if (typeof run?.id !== "number" || typeof fullName !== "string") return null;
  return {
    repo: fullName,
    runID: run.id as number,
    branch: typeof run.head_branch === "string" ? (run.head_branch as string) : null,
    action: typeof p.action === "string" ? (p.action as string) : "",
    run: {
      id: run.id as number,
      name: typeof run.name === "string" ? (run.name as string) : null,
      event: typeof run.event === "string" ? (run.event as string) : null,
      status: typeof run.status === "string" ? (run.status as string) : "",
      conclusion:
        typeof run.conclusion === "string" ? (run.conclusion as string) : null,
      createdAt: typeof run.created_at === "string" ? (run.created_at as string) : null,
      runStartedAt:
        typeof run.run_started_at === "string"
          ? (run.run_started_at as string)
          : null,
      updatedAt: typeof run.updated_at === "string" ? (run.updated_at as string) : null,
    },
    repository: {
      id: typeof p.repository?.id === "number" ? (p.repository.id as number) : null,
      fullName,
    },
  };
}

/** Repo that owns a GitLab subscription target, for the webhook match. */
function gitlabTargetProject(subscription: PushToStartSubscription): number | null {
  const id = (subscription.target as { gitlab?: { projectID?: unknown } }).gitlab
    ?.projectID;
  return typeof id === "number" ? id : null;
}

function githubTargetRepo(
  subscription: PushToStartSubscription
): string | null {
  const t = (subscription.target as {
    github?: { owner?: unknown; repo?: unknown };
  }).github;
  return t && typeof t.owner === "string" && typeof t.repo === "string"
    ? `${t.owner}/${t.repo}`.toLowerCase()
    : null;
}

/** Which subscription covers this payload, if any. */
export function matchGitLab(
  subscriptions: PushToStartSubscription[],
  start: GitLabStart
): PushToStartSubscription | null {
  return (
    subscriptions.find(
      (s) =>
        s.provider === "gitlab" &&
        gitlabTargetProject(s) === start.projectID &&
        (s.ref == null || s.ref === start.ref)
    ) ?? null
  );
}

export function matchGitHub(
  subscriptions: PushToStartSubscription[],
  start: GitHubStart
): PushToStartSubscription | null {
  const repo = start.repo.toLowerCase();
  return (
    subscriptions.find(
      (s) =>
        s.provider === "github" &&
        (s.ref == null || s.ref === start.branch) &&
        githubTargetRepo(s) === repo
    ) ?? null
  );
}

/** Target key of one subscription, as the app sends it in registrations. */
export function targetKey(subscription: PushToStartSubscription): string {
  const t = subscription.target as Record<string, unknown>;
  if (subscription.provider === "gitlab") {
    return `gitlab:${(t.gitlab as { projectID?: number })?.projectID}`;
  }
  const g = t.github as { owner?: string; repo?: string } | undefined;
  return `github:${g?.owner}/${g?.repo}`.toLowerCase();
}
