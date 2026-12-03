/**
 * Webhook receiver: `POST /v1/hooks/:installId/:hookToken`. The Git
 * host (configured by the app with its own token, on the device) POSTs
 * its pipeline events here; the relay verifies them, builds the
 * content state straight from the payload and pushes it to APNs.
 *
 * Anything unverifiable, malformed or unmatched is dropped silently so
 * the caller always sees `204` (no registration oracle).
 */
import type { ApnsClient } from "./apns.js";
import {
  applyWorkflowJob,
  applyWorkflowRun,
  gitlabPipelineHook,
  githubRunState,
  parseWorkflowJob,
  parseWorkflowRun,
  type ContentState,
  type HookResult,
} from "./mapper.js";
import {
  hookToken,
  safeEqual,
  verifyGitHubSignature,
  verifyGitLabToken,
} from "./signing.js";
import type { ActivityRecord, Store } from "./store.js";

/** GitHub payloads can reach 25 MB; the events used here are tens of KB. */
export const MAX_HOOK_BODY_BYTES = 2_000_000;

export interface HookRequest {
  installId: string;
  /** `:hookToken` path segment. */
  pathToken: string;
  header(name: string): string | undefined;
  rawBody: Uint8Array;
}

export interface HookDeps {
  store: Store;
  apns: ApnsClient | null;
  hookSecret: string;
  now: () => Date;
}

/** Priority 10 for the first push and status/stage changes, 5 for
 * progress-only updates (CONTRACT.md, APNs payload). */
export function pushPriority(
  previous: ContentState | null,
  next: ContentState
): 5 | 10 {
  if (previous == null) return 10;
  const changed =
    previous.status !== next.status ||
    previous.stage !== next.stage ||
    JSON.stringify(previous.stages) !== JSON.stringify(next.stages);
  return changed ? 10 : 5;
}

/** Handles one delivery; resolves to the number of activities pushed. */
export async function handleHook(
  req: HookRequest,
  deps: HookDeps
): Promise<number> {
  if (req.rawBody.length > MAX_HOOK_BODY_BYTES) return 0;
  const token = hookToken(deps.hookSecret, req.installId);
  if (!safeEqual(req.pathToken, token)) return 0;

  const gitlabEvent = req.header("X-Gitlab-Event");
  const githubEvent = req.header("X-GitHub-Event");
  if (!gitlabEvent && !githubEvent) return 0;
  if (gitlabEvent) {
    if (!verifyGitLabToken(req.header("X-Gitlab-Token"), token)) return 0;
  } else if (
    !verifyGitHubSignature(req.header("X-Hub-Signature-256"), req.rawBody, token)
  ) {
    return 0;
  }

  let payload: unknown;
  try {
    payload = JSON.parse(Buffer.from(req.rawBody).toString("utf8"));
  } catch {
    return 0;
  }

  const rows = await deps.store.rowsForInstall(req.installId, deps.now());
  if (gitlabEvent === "Pipeline Hook") return gitlabHook(payload, rows, deps);
  if (githubEvent === "workflow_run" || githubEvent === "workflow_job") {
    return githubHook(githubEvent, payload, rows, deps);
  }
  return 0;
}

async function gitlabHook(
  payload: unknown,
  rows: ActivityRecord[],
  deps: HookDeps
): Promise<number> {
  const now = deps.now();
  const hook = gitlabPipelineHook(payload, now);
  if (!hook) return 0;
  const matched = rows.filter((row) => {
    if (row.provider !== "gitlab") return false;
    const t = (row.target as {
      gitlab?: { projectID?: number; pipelineID?: number };
    }).gitlab;
    return t?.projectID === hook.projectID && t?.pipelineID === hook.pipelineID;
  });
  for (const row of matched) {
    const seen = { previous: null as ContentState | null };
    await deps.store.mutateHookState(row.id, (s) => {
      seen.previous = s.last ?? null;
      return hook.terminal ? s : { ...s, last: hook.state };
    });
    await deliver(row, hook, seen.previous, deps, now);
  }
  return matched.length;
}

async function githubHook(
  event: "workflow_run" | "workflow_job",
  payload: unknown,
  rows: ActivityRecord[],
  deps: HookDeps
): Promise<number> {
  const now = deps.now();
  const run = event === "workflow_run" ? parseWorkflowRun(payload) : null;
  const job = event === "workflow_job" ? parseWorkflowJob(payload) : null;
  const target = run ?? job;
  if (!target) return 0;
  const repo = target.repo.toLowerCase();

  const matched = rows.filter((row) => {
    if (row.provider !== "github") return false;
    const t = (row.target as {
      github?: { owner?: string; repo?: string; runID?: number };
    }).github;
    return (
      t?.runID === target.runID &&
      `${t.owner}/${t.repo}`.toLowerCase() === repo
    );
  });
  for (const row of matched) {
    const seen = {
      result: null as HookResult | null,
      previous: null as ContentState | null,
    };
    await deps.store.mutateHookState(row.id, (s) => {
      const next = run
        ? applyWorkflowRun(s, run.run)
        : applyWorkflowJob(s, (job as NonNullable<typeof job>).job);
      seen.previous = s.last ?? null;
      seen.result = githubRunState(next, row.createdAt, now);
      return seen.result && !seen.result.terminal
        ? { ...next, last: seen.result.state }
        : next;
    });
    if (seen.result) {
      await deliver(row, seen.result, seen.previous, deps, now);
    }
  }
  return matched.length;
}

/** Pushes `end` (and drops the row) when final, an `update` when the
 * state changed since the last push; stale tokens drop the row. */
async function deliver(
  row: ActivityRecord,
  result: HookResult,
  previous: ContentState | null,
  deps: HookDeps,
  now: Date
): Promise<void> {
  const { apns, store } = deps;
  if (result.terminal) {
    await apns
      ?.send({
        environment: row.environment,
        pushToken: row.pushToken,
        activityId: row.activityId,
        event: "end",
        contentState: result.state,
        priority: 10,
        now,
      })
      .catch(() => {});
    await store.deleteById(row.id);
    return;
  }
  if (!apns || JSON.stringify(previous) === JSON.stringify(result.state)) return;
  const sent = await apns
    .send({
      environment: row.environment,
      pushToken: row.pushToken,
      activityId: row.activityId,
      event: "update",
      contentState: result.state,
      priority: pushPriority(previous, result.state),
      now,
    })
    .catch(() => null);
  if (sent?.unregistered) await store.deleteById(row.id);
}
