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

export interface AppEnv {
  store: Store;
  apns: ApnsClient | null;
  now: () => Date;
  /** Server key the per-install webhook tokens are derived from. */
  hookSecret: string;
  /** Public origin the hook URLs are built against (no trailing slash). */
  publicBaseURL: string;
}

const PROVIDERS = new Set(["gitlab", "github", "bitbucket"]);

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

  app.get("/healthz", (c) => c.json({ ok: true }));

  app.use("/v1/live-activities", authMiddleware(env.store as unknown as Installs));
  app.use("/v1/live-activities/*", authMiddleware(env.store as unknown as Installs));

  app.post("/v1/live-activities", async (c) => {
    const installId = c.get("installId") as string;
    let body: RegisterBody;
    try {
      body = (await c.req.json()) as RegisterBody;
    } catch {
      return c.json({ error: "invalid JSON" }, 400);
    }
    const invalid = validate(body);
    if (invalid) return c.json({ error: `invalid ${invalid}` }, 400);
    await env.store.upsertActivity({
      installId,
      activityId: body.activityId as string,
      pushToken: body.pushToken as string,
      environment: body.environment as "sandbox" | "production",
      provider: body.provider as "gitlab" | "github" | "bitbucket",
      target: body.target as Record<string, unknown>,
      attributes: body.attributes as Record<string, unknown>,
    });
    return c.json({
      hookURL: `${env.publicBaseURL}/v1/hooks/${encodeURIComponent(installId)}/${hookToken(
        env.hookSecret,
        installId
      )}`,
    });
  });

  app.delete("/v1/live-activities/:activityId", async (c) => {
    const installId = c.get("installId") as string;
    await env.store.deleteActivity(installId, c.req.param("activityId"));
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
        }
      );
    } catch {
      // A hook must never fail loudly: the Git host would disable it.
    }
    return c.body(null, 204);
  });

  return app;
}
