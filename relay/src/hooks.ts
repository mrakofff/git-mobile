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
  contentState as makeContentState,
  gitHubCiStatus,
  gitlabPipelineHook,
  githubRunState,
  parseTimestamp,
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
import type {
  ActivityRecord,
  PushToStartSubscription,
  Store,
  StartTokenRecord,
} from "./store.js";
import {
  gitlabPipelineEvent,
  githubJobEvent,
  githubRunEvent,
  type EventEnvelope,
} from "./events.js";
import { subscribersFor, type Fanout } from "./fanout.js";
import {
  ATTRIBUTES_TYPE,
  encodeStartAttributes,
  gitlabStart,
  isStarting,
  matchGitHub,
  matchGitLab,
  parseGitHubRun,
  targetKey,
} from "./pushtostart.js";

/** GitHub actions meaning "a run just appeared". */
export const START_RUN_ACTIONS = new Set(["requested", "in_progress"]);

/** A run that just appeared: no jobs known yet, only the run status. */
function githubStartState(
  event: NonNullable<ReturnType<typeof parseGitHubRun>>,
  now: Date
): ContentState {
  const startedAt =
    parseTimestamp(event.run.runStartedAt) ?? parseTimestamp(event.run.createdAt);
  return makeContentState(
    {
      status: gitHubCiStatus(event.run.status, event.run.conclusion),
      startedAt,
      createdAt: startedAt ?? now,
      duration: null,
    },
    [],
    now
  );
}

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
  /** Live-events fanout; omitted in tests that do not care. */
  fanout?: Fanout;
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

  // Live events: the accepted, verified delivery is stored (ring buffer,
  // TTL 24 h) and dispatched to the install's event subscribers. Failure
  // here must not fail the hook — APNs paths already ran/won't run.
  await fanoutEvent(req.installId, gitlabEvent ?? null, githubEvent, payload, deps, log);

  // Push-to-start: the same delivery may boot a card for a standing
  // subscription that has no activity row yet — but only when no activity
  // row matched this very pipeline; an already-tracked pipeline gets its
  // updates from the registration path above, not a second card.
  if (result.count > 0) return result.count;
  if (gitlabEvent === "Pipeline Hook") {
    await startFromPipelineHook(req.installId, payload, deps, log);
  } else if (githubEvent === "workflow_run") {
    await startFromWorkflowRun(req.installId, payload, deps, log);
  }
  return result.count;
}

/** Reduces the accepted payload to an envelope, appends it and
 * dispatches to the install's matching live-events subscriptions.
 * Never throws: the hook answers 204 regardless. */
export async function fanoutEvent(
  installId: string,
  gitlabEvent: string | null,
  githubEvent: string | undefined,
  payload: unknown,
  deps: HookDeps,
  log: Logger
): Promise<void> {
  const envelope: EventEnvelope | null =
    gitlabEvent === "Pipeline Hook"
      ? gitlabPipelineEvent(payload, deps.now())
      : githubEvent === "workflow_run"
        ? githubRunEvent(payload, deps.now())
        : githubEvent === "workflow_job"
          ? githubJobEvent(payload, deps.now())
          : null;
  if (!envelope) return;
  try {
    const stored = await deps.store.appendEvent(installId, envelope);
    const subscriptions = await deps.store.eventSubscriptions(installId, deps.now());
    const receivers = subscribersFor(subscriptions, envelope);
    if (receivers.length > 0) {
      deps.fanout?.dispatch(installId, stored);
    }
    log(
      `event install=${installId8(installId)} kind=${envelope.kind} id=${stored.id} subscribers=${receivers.length}`
    );
  } catch (error) {
    log(
      `event install=${installId8(installId)} failed error=${error instanceof Error ? error.name : "unknown"}`
    );
  }
}

/** The branch watermark for GitLab start attributes: `projectPath`,
 * `ref`, pipeline number and web URL all come straight from the hook
 * payload. Derives what the activity shows before its first update. */
function gitlabStartAttributes(
  payload: Record<string, unknown>,
  state: { pipelineNumber: number; ref: string | null }
): {
  projectPath: string;
  ref: string;
  pipelineNumber: number;
  webURL: string | null;
} | null {
  const attrs = payload.object_attributes as
    | { iid?: unknown; ref?: unknown; url?: unknown }
    | undefined;
  const path = (payload.project as { path_with_namespace?: unknown } | undefined)
    ?.path_with_namespace;
  if (typeof path !== "string" || !path) return null;
  return {
    projectPath: path,
    ref: state.ref ?? (typeof attrs?.ref === "string" ? attrs.ref : "main"),
    pipelineNumber: typeof attrs?.iid === "number" ? attrs.iid : state.pipelineNumber,
    webURL: typeof attrs?.url === "string" ? attrs.url : null,
  };
}

/** One standing subscription may start a card for a brand-new pipeline. */
async function startFromPipelineHook(
  installId: string,
  payload: unknown,
  deps: HookDeps,
  log: Logger
): Promise<void> {
  const now = deps.now();
  const start = gitlabStart(payload, now);  if (!start) return;
  const record = await deps.store.startToken(installId, now);
  if (!record || record.subscriptions.length === 0) return;
  const subscription = matchGitLab(record.subscriptions, start);
  if (!subscription) return;
  const attributes = gitlabStartAttributes(
    payload as Record<string, unknown>,
    { pipelineNumber: start.pipelineID, ref: start.ref }
  );
  if (!attributes || !isStarting(start.state.status)) {
    log(`start install=${installId8(installId)} skipped=not_startable`);
    return;
  }
  await sendStart(
    record,
    subscription,
    start.pipelineID,
    encodeStartAttributes(attributes),
    start.state,
    deps,
    now,
    log
  );
}

/** A fresh `workflow_run requested/in_progress` may start a card. */
async function startFromWorkflowRun(
  installId: string,
  payload: unknown,
  deps: HookDeps,
  log: Logger
): Promise<void> {
  const now = deps.now();
  const event = parseGitHubRun(payload);
  if (!event || !START_RUN_ACTIONS.has(event.action)) return;
  const record = await deps.store.startToken(installId, now);
  if (!record || record.subscriptions.length === 0) return;
  const subscription = matchGitHub(record.subscriptions, event);
  if (!subscription) return;
  if (!isStarting(gitHubCiStatus(event.run.status, event.run.conclusion))) {
    log(`start install=${installId8(installId)} skipped=not_startable`);
    return;
  }
  await sendStart(
    record,
    subscription,
    event.runID,
    encodeStartAttributes({
      projectPath: event.repo,
      ref: event.branch ?? "main",
      pipelineNumber: event.runID,
      webURL: `https://github.com/${event.repo}/actions/runs/${event.runID}`,
    }),
    githubStartState(event, now),
    deps,
    now,
    log
  );
}

async function sendStart(
  record: StartTokenRecord,
  subscription: PushToStartSubscription,
  pipelineID: number,
  attributes: Record<string, unknown>,
  contentState: ContentState,
  deps: HookDeps,
  now: Date,
  log: Logger
): Promise<void> {
  const head = `start install=${installId8(record.installId)}`;
  const key = targetKey(subscription);
  const first = await deps.store.claimStart(record.installId, key, pipelineID);
  if (!first) {
    log(`${head} skipped=already_started target=${sanitize(key, 40)}`);
    return;
  }
  const { apns, store } = deps;
  if (!apns) {
    log(`${head} skipped=no_apns target=${sanitize(key, 40)}`);
    await store.forgetStarted(record.installId, key, pipelineID);
    return;
  }
  let error: unknown = null;
  const sent = await apns
    .sendStart({
      environment: record.environment,
      pushToken: record.pushToken,
      priority: 10,
      now,
      attributesType: ATTRIBUTES_TYPE,
      attributes,
      contentState,
    })
    .catch((e: unknown) => {
      error = e;
      return null;
    });
  if (sent?.unregistered) {
    await store.forgetStarted(record.installId, key, pipelineID);
    await store.deleteStartToken(record.installId);
  }
  const name = error instanceof Error ? error.name : "unknown";
  log(
    sent
      ? `${head} status=${sent.status} reason=${sanitize(sent.reason)} apns-id=${sanitize(sent.apnsId, 40)} target=${sanitize(key, 40)}`
      : `${head} failed error=${name} target=${sanitize(key, 40)}`
  );
  if (!sent?.ok && sent != null) {
    await store.forgetStarted(record.installId, key, pipelineID);
  }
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
