/**
 * Webhook receiver: `POST /v1/hooks/:installId/:hookToken`. The Git
 * host (configured by the app with its own token, on the device) POSTs
 * its pipeline events here; the relay verifies them, builds the
 * content state straight from the payload and pushes it to APNs.
 *
 * Anything unverifiable, malformed or unmatched is dropped silently so
 * the caller always sees `204` (no registration oracle).
 */
import type { ApnsClient, ApnsResult } from "./apns.js";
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
import { consoleLogger, installId8, sanitize, type Logger } from "./logger.js";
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
  log?: Logger;
}

/** One hook's tally: rows matched and whether it was a final state. */
interface Matched {
  count: number;
  terminal: boolean;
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

/** Handles one delivery; resolves to the number of activities pushed.
 * Logs exactly one `hook … outcome=` line; the HTTP answer is unaffected. */
export async function handleHook(
  req: HookRequest,
  deps: HookDeps
): Promise<number> {
  const log = deps.log ?? consoleLogger;
  const install = installId8(req.installId);
  const done = (outcome: string, extra = ""): void =>
    log(`hook install=${install}${extra} outcome=${outcome}`);

  if (req.rawBody.length > MAX_HOOK_BODY_BYTES) {
    done("too_large");
    return 0;
  }
  const token = hookToken(deps.hookSecret, req.installId);
  if (!safeEqual(req.pathToken, token)) {
    done("bad_path_token");
    return 0;
  }

  const gitlabEvent = req.header("X-Gitlab-Event");
  const githubEvent = req.header("X-GitHub-Event");
  if (!gitlabEvent && !githubEvent) {
    done("no_event_header");
    return 0;
  }
  const event = ` event=${sanitize(gitlabEvent || githubEvent)}`;
  if (gitlabEvent) {
    if (!verifyGitLabToken(req.header("X-Gitlab-Token"), token)) {
      done("bad_signature", event);
      return 0;
    }
  } else if (
    !verifyGitHubSignature(req.header("X-Hub-Signature-256"), req.rawBody, token)
  ) {
    done("bad_signature", event);
    return 0;
  }

  let payload: unknown;
  try {
    payload = JSON.parse(Buffer.from(req.rawBody).toString("utf8"));
  } catch {
    done("bad_json", event);
    return 0;
  }

  let result: Matched | null = null;
  if (gitlabEvent === "Pipeline Hook" || githubEvent === "workflow_run" || githubEvent === "workflow_job") {
    const rows = await deps.store.rowsForInstall(req.installId, deps.now());
    result =
      gitlabEvent === "Pipeline Hook"
        ? await gitlabHook(payload, rows, deps, log)
        : await githubHook(githubEvent as "workflow_run" | "workflow_job", payload, rows, deps, log);
    if (result == null) {
      done("bad_json", event);
      return 0;
    }
  } else {
    done("unknown_event", event);
    return 0;
  }
  if (result.count === 0) done("no_matching_row", event);
  else done(`${result.terminal ? "terminal" : "delivered"}(${result.count})`, event);
  return result.count;
}

async function gitlabHook(
  payload: unknown,
  rows: ActivityRecord[],
  deps: HookDeps,
  log: Logger
): Promise<Matched | null> {
  const now = deps.now();
  const hook = gitlabPipelineHook(payload, now);
  if (!hook) return null;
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
    await deliver(row, hook, seen.previous, deps, now, log);
  }
  return { count: matched.length, terminal: hook.terminal };
}

async function githubHook(
  event: "workflow_run" | "workflow_job",
  payload: unknown,
  rows: ActivityRecord[],
  deps: HookDeps,
  log: Logger
): Promise<Matched | null> {
  const now = deps.now();
  const run = event === "workflow_run" ? parseWorkflowRun(payload) : null;
  const job = event === "workflow_job" ? parseWorkflowJob(payload) : null;
  const target = run ?? job;
  if (!target) return null;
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
  let terminal = false;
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
      terminal ||= seen.result.terminal;
      await deliver(row, seen.result, seen.previous, deps, now, log);
    }
  }
  return { count: matched.length, terminal };
}

/** Logs one APNs attempt: status/reason/apns-id only, never the token or JWT. */
function logPush(
  log: Logger,
  row: ActivityRecord,
  event: "update" | "end",
  res: ApnsResult | null,
  error: unknown,
  extra = ""
): void {
  const head = `apns install=${installId8(row.installId)} event=${event} env=${row.environment}`;
  if (!res) {
    const name = error instanceof Error ? error.name : "unknown";
    const code = (error as { code?: unknown } | null)?.code;
    log(`${head} failed error=${name}${typeof code === "string" ? `/${sanitize(code)}` : ""}`);
    return;
  }
  log(
    `${head} status=${res.status} reason=${sanitize(res.reason)} apns-id=${sanitize(res.apnsId, 40)}${extra}`
  );
}

/** Pushes `end` (and drops the row) when final, an `update` when the
 * state changed since the last push; stale tokens drop the row. */
async function deliver(
  row: ActivityRecord,
  result: HookResult,
  previous: ContentState | null,
  deps: HookDeps,
  now: Date,
  log: Logger
): Promise<void> {
  const { apns, store } = deps;
  if (result.terminal) {
    if (apns) {
      let error: unknown = null;
      const sent = await apns
        .send({
          environment: row.environment,
          pushToken: row.pushToken,
          activityId: row.activityId,
          event: "end",
          contentState: result.state,
          priority: 10,
          now,
        })
        .catch((e: unknown) => {
          error = e;
          return null;
        });
      logPush(log, row, "end", sent, error, " row=deleted");
    }
    await store.deleteById(row.id);
    return;
  }
  if (!apns || JSON.stringify(previous) === JSON.stringify(result.state)) return;
  let error: unknown = null;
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
    .catch((e: unknown) => {
      error = e;
      return null;
    });
  if (sent?.unregistered) await store.deleteById(row.id);
  logPush(log, row, "update", sent, error, sent?.unregistered ? " row=deleted" : "");
}
