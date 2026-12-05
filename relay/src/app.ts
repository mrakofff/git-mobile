/**
 * HTTP app: the /v1 routes from CONTRACT.md. Built through
 * `createApp(deps)` so tests can plug a MemoryStore.
 */
import { Hono } from "hono";
import { authMiddleware, type Installs } from "./auth.js";
import type { Store } from "./store.js";
import type { ApnsClient } from "./apns.js";
import { handleHook } from "./hooks.js";
import { hookToken } from "./signing.js";
import { createFanout, type Fanout, type LiveSubscription } from "./fanout.js";
import { EVENT_KINDS } from "./events.js";
import { consoleLogger, installId8, redactPath, sanitize, type Logger } from "./logger.js";

export interface AppEnv {
  store: Store;
  apns: ApnsClient | null;
  now: () => Date;
  /** Server key the per-install webhook tokens are derived from. */
  hookSecret: string;
  /** Public origin the hook URLs are built against (no trailing slash). */
  publicBaseURL: string;
  /** One-line operational log sink (default: console). */
  log?: Logger;
  /** Live-events dispatch seam; a default one when omitted. */
  fanout?: Fanout;
}

const PROVIDERS = new Set(["gitlab", "github", "bitbucket"]);

/** A subscription target's project identifiers: what a webhook is
 * matched against. No secret can appear here (validated keys only). */
function validateSubscriptionTarget(
  provider: string,
  target: Record<string, unknown>
): string | null {
  if (provider === "gitlab") {
    // A subscription matches every pipeline of the project, so only the
    // project id is required, not a pipeline id.
    const g = target.gitlab as { projectID?: unknown } | undefined;
    return isPositiveInt(g?.projectID) ? null : "subscriptions.gitlab";
  }
  if (provider === "github") {
    const g = target.github as { owner?: unknown; repo?: unknown } | undefined;
    return typeof g?.owner === "string" && g.owner && typeof g?.repo === "string" && g.repo
      ? null
      : "subscriptions.github";
  }
  const b = target.bitbucket as
    | { workspace?: unknown; repoSlug?: unknown }
    | undefined;
  return typeof b?.workspace === "string" &&
    b.workspace &&
    typeof b?.repoSlug === "string" &&
    b.repoSlug
    ? null
    : "subscriptions.bitbucket";
}

declare module "hono" {
  interface ContextVariableMap {
    installId: string;
  }
}

interface RegisterBody {
  activityId?: unknown;
  pushToken?: unknown;
  environment?: unknown;
  provider?: unknown;
  target?: unknown;
  attributes?: unknown;
}

interface StartRegistrationBody {
  pushToken?: unknown;
  environment?: unknown;
  subscriptions?: unknown;
}

interface SubscriptionsBody {
  subscriptions?: unknown;
}

const EVENT_KIND_SET = new Set<string>(EVENT_KINDS);

/** Only the shared subscription shape: project-level target (same
 * nesting as push-to-start), optional ref, optional kinds filter. */
function validateEventSubscriptions(body: SubscriptionsBody): string | null {
  if (!Array.isArray(body.subscriptions)) return "subscriptions";
  for (const raw of body.subscriptions) {
    if (typeof raw !== "object" || raw == null) return "subscriptions";
    const s = raw as {
      provider?: unknown;
      target?: unknown;
      ref?: unknown;
      kinds?: unknown;
    };
    if (typeof s.provider !== "string" || !PROVIDERS.has(s.provider))
      return "subscriptions.provider";
    const target = s.target;
    if (typeof target !== "object" || target == null) return "subscriptions.target";
    const t = target as Record<string, any>;
    const count = ["gitlab", "github", "bitbucket"].filter((k) => t[k] != null).length;
    if (count !== 1) return "subscriptions.target";
    const problem = validateSubscriptionTarget(s.provider as string, t);
    if (problem) return problem;
    if (s.ref != null && typeof s.ref !== "string") return "subscriptions.ref";
    if (s.kinds != null) {
      if (!Array.isArray(s.kinds)) return "subscriptions.kinds";
      for (const k of s.kinds) {
        if (typeof k !== "string" || !EVENT_KIND_SET.has(k)) return "subscriptions.kinds";
      }
    }
  }
  return null;
}

function validateStartRegistration(body: StartRegistrationBody): string | null {
  if (typeof body.pushToken !== "string" || !/^[0-9a-fA-F]{32,256}$/.test(body.pushToken))
    return "pushToken";
  if (body.environment !== "sandbox" && body.environment !== "production")
    return "environment";
  if (!Array.isArray(body.subscriptions)) return "subscriptions";
  for (const raw of body.subscriptions) {
    if (typeof raw !== "object" || raw == null) return "subscriptions";
    const s = raw as {
      provider?: unknown;
      target?: unknown;
      ref?: unknown;
    };
    if (typeof s.provider !== "string" || !PROVIDERS.has(s.provider))
      return "subscriptions.provider";
    const target = s.target;
    if (typeof target !== "object" || target == null) return "subscriptions.target";
    const t = target as Record<string, any>;
    const count = ["gitlab", "github", "bitbucket"].filter((k) => t[k] != null).length;
    if (count !== 1) return "subscriptions.target";
    const problem = validateSubscriptionTarget(s.provider as string, t);
    if (problem) return problem;
    if (s.ref != null && typeof s.ref !== "string") return "subscriptions.ref";
  }
  return null;
}

/* eslint-disable @typescript-eslint/no-explicit-any */
function validate(body: RegisterBody): string | null {
  if (typeof body.activityId !== "string" || !body.activityId || body.activityId.length > 200)
    return "activityId";
  if (typeof body.pushToken !== "string" || !/^[0-9a-fA-F]{32,256}$/.test(body.pushToken))
    return "pushToken";
  if (body.environment !== "sandbox" && body.environment !== "production")
    return "environment";
  if (typeof body.provider !== "string" || !PROVIDERS.has(body.provider))
    return "provider";
  const target = body.target;
  if (typeof target !== "object" || target == null) return "target";
  const t = target as Record<string, any>;
  const count = ["gitlab", "github", "bitbucket"].filter((k) => t[k] != null).length;
  if (count !== 1) return "target";
  if (body.provider === "gitlab") {
    const g = t.gitlab;
    if (!isPositiveInt(g?.projectID) || !isPositiveInt(g?.pipelineID)) return "target.gitlab";
  } else if (body.provider === "github") {
    const g = t.github;
    if (typeof g?.owner !== "string" || !g.owner || typeof g?.repo !== "string" || !g.repo)
      return "target.github";
    if (!isPositiveInt(g?.runID)) return "target.github";
  } else {
    const b = t.bitbucket;
    if (
      typeof b?.workspace !== "string" ||
      !b.workspace ||
      typeof b?.repoSlug !== "string" ||
      !b.repoSlug ||
      typeof b?.pipelineUUID !== "string" ||
      !b.pipelineUUID
    )
      return "target.bitbucket";
  }
  if (typeof body.attributes !== "object" || body.attributes == null) return "attributes";
  return null;
}

function isPositiveInt(v: unknown): boolean {
  return typeof v === "number" && Number.isInteger(v) && v > 0;
}

export function createApp(env: AppEnv): Hono {
  const app = new Hono();
  const log = env.log ?? consoleLogger;
  const fanout = env.fanout ?? createFanout();

  // One line per request: method, redacted path, status, duration.
  app.use("*", async (c, next) => {
    const started = Date.now();
    await next();
    log(
      `req ${sanitize(c.req.method, 10)} ${redactPath(c.req.path)} ${c.res.status} ${Date.now() - started}ms`
    );
  });

  app.get("/healthz", (c) => c.json({ ok: true }));

  app.use("/v1/live-activities", authMiddleware(env.store as unknown as Installs));
  app.use("/v1/live-activities/*", authMiddleware(env.store as unknown as Installs));
  app.use("/v1/push-to-start", authMiddleware(env.store as unknown as Installs));
  app.use("/v1/subscriptions", authMiddleware(env.store as unknown as Installs));

  app.post("/v1/live-activities", async (c) => {
    const installId = c.get("installId") as string;
    let body: RegisterBody;
    try {
      body = (await c.req.json()) as RegisterBody;
    } catch {
      log(`register install=${installId8(installId)} rejected=400 reason=invalid_json`);
      return c.json({ error: "invalid JSON" }, 400);
    }
    const invalid = validate(body);
    if (invalid) {
      log(`register install=${installId8(installId)} rejected=400 reason=invalid_${invalid}`);
      return c.json({ error: `invalid ${invalid}` }, 400);
    }
    const created = await env.store.upsertActivity({
      installId,
      activityId: body.activityId as string,
      pushToken: body.pushToken as string,
      environment: body.environment as "sandbox" | "production",
      provider: body.provider as "gitlab" | "github" | "bitbucket",
      target: body.target as Record<string, unknown>,
      attributes: body.attributes as Record<string, unknown>,
    });
    log(
      `register install=${installId8(installId)} provider=${body.provider as string} env=${body.environment as string} ${created ? "new" : "updated"}`
    );
    return c.json({
      hookURL: `${env.publicBaseURL}/v1/hooks/${encodeURIComponent(installId)}/${hookToken(
        env.hookSecret,
        installId
      )}`,
    });
  });

  app.delete("/v1/live-activities/:activityId", async (c) => {
    const installId = c.get("installId") as string;
    const removed = await env.store.deleteActivity(installId, c.req.param("activityId"));
    log(`unregister install=${installId8(installId)} ${removed ? "removed" : "absent"}`);
    return c.body(null, 204);
  });

  /** Registers or replaces the install's push-to-start token together
   * with the full subscription list (a replace, not a merge: the app is
   * the single source of truth for what it follows). */
  app.post("/v1/push-to-start", async (c) => {
    const installId = c.get("installId") as string;
    let body: StartRegistrationBody;
    try {
      body = (await c.req.json()) as StartRegistrationBody;
    } catch {
      log(`start-reg install=${installId8(installId)} rejected=400 reason=invalid_json`);
      return c.json({ error: "invalid JSON" }, 400);
    }
    const invalid = validateStartRegistration(body);
    if (invalid) {
      log(`start-reg install=${installId8(installId)} rejected=400 reason=invalid_${invalid}`);
      return c.json({ error: `invalid ${invalid}` }, 400);
    }
    const subscriptions = (body.subscriptions as Array<{
      provider: "gitlab" | "github" | "bitbucket";
      target: Record<string, unknown>;
      ref?: string;
    }>).map((s) => ({
      provider: s.provider,
      target: s.target,
      ref: s.ref ?? null,
    }));
    const created = await env.store.upsertStartToken({
      installId,
      pushToken: body.pushToken as string,
      environment: body.environment as "sandbox" | "production",
      subscriptions,
    });
    log(
      `start-reg install=${installId8(installId)} subscriptions=${subscriptions.length} ${created ? "new" : "updated"}`
    );
    return c.json({
      hookURL: `${env.publicBaseURL}/v1/hooks/${encodeURIComponent(installId)}/${hookToken(
        env.hookSecret,
        installId
      )}`,
    });
  });

  /** Removes the push-to-start registration (token + subscriptions). */
  app.delete("/v1/push-to-start", async (c) => {
    const installId = c.get("installId") as string;
    const removed = await env.store.deleteStartToken(installId);
    log(`start-unreg install=${installId8(installId)} ${removed ? "removed" : "absent"}`);
    return c.body(null, 204);
  });

  /** Live-events subscriptions: a replace of the whole list (the app is
   * the single source of truth), same semantics as push-to-start. The
   * app syncs this on its own cadence; hook fanout matches these. */
  app.post("/v1/subscriptions", async (c) => {
    const installId = c.get("installId") as string;
    let body: SubscriptionsBody;
    try {
      body = (await c.req.json()) as SubscriptionsBody;
    } catch {
      log(`subscriptions install=${installId8(installId)} rejected=400 reason=invalid_json`);
      return c.json({ error: "invalid JSON" }, 400);
    }
    const invalid = validateEventSubscriptions(body);
    if (invalid) {
      log(`subscriptions install=${installId8(installId)} rejected=400 reason=invalid_${invalid}`);
      return c.json({ error: `invalid ${invalid}` }, 400);
    }
    const subscriptions = (body.subscriptions as LiveSubscription[]).map((s) => ({
      ...s,
      ref: s.ref ?? null,
      kinds: s.kinds ?? null,
    }));
    const created = await env.store.replaceEventSubscriptions(installId, subscriptions);
    log(
      `subscriptions install=${installId8(installId)} count=${subscriptions.length} ${created ? "new" : "updated"}`
    );
    return c.body(null, 204);
  });

  /** Removes the install's live-events subscriptions. */
  app.delete("/v1/subscriptions", async (c) => {
    const installId = c.get("installId") as string;
    const removed = await env.store.deleteEventSubscriptions(installId);
    log(`subscriptions-unreg install=${installId8(installId)} ${removed ? "removed" : "absent"}`);
    return c.body(null, 204);
  });

  app.post("/v1/hooks/:installId/:hookToken", async (c) => {
    try {
      const rawBody = new Uint8Array(await c.req.arrayBuffer());
      await handleHook(
        {
          installId: c.req.param("installId"),
          pathToken: c.req.param("hookToken"),
          header: (name) => c.req.header(name),
          rawBody,
        },
        {
          store: env.store,
          apns: env.apns,
          hookSecret: env.hookSecret,
          now: env.now,
          log,
          fanout,
        }
      );
    } catch (error) {
      // A hook must never fail loudly: the Git host would disable it.
      log(`hook install=${installId8(c.req.param("installId"))} outcome=error error=${error instanceof Error ? error.name : "unknown"}`);
    }
    return c.body(null, 204);
  });

  return app;
}
