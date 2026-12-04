import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { createApp, type AppEnv } from "../src/app.js";
import { MemoryStore } from "../src/store.js";
import { hookToken } from "../src/signing.js";
import { HOOK_SECRET } from "./helpers.js";

function makeEnv(
  overrides: Partial<AppEnv> = {}
): { env: AppEnv; store: MemoryStore } {
  const store = new MemoryStore();
  const env: AppEnv = {
    store,
    apns: null,
    now: () => new Date("2026-06-01T12:00:00Z"),
    hookSecret: HOOK_SECRET,
    publicBaseURL: "https://relay.example.com",
    log: () => {},
    ...overrides,
  };
  return { env, store };
}

const VALID = {
  activityId: "act-1",
  pushToken: "a".repeat(64),
  environment: "sandbox",
  provider: "gitlab",
  target: { gitlab: { projectID: 1, pipelineID: 2 } },
  attributes: { projectPath: "g/p", ref: "main", pipelineNumber: 2, webURL: "https://x" },
};

function authHeaders(id = "11111111-1111-4111-8111-111111111111", secret = "s3cret"): Record<string, string> {
  return { "X-Install-Id": id, Authorization: `Bearer ${secret}`, "Content-Type": "application/json" };
}

describe("POST /v1/live-activities", () => {
  it("registers TOFU and returns the deterministic hook URL", async () => {
    const { env, store } = makeEnv();
    const app = createApp(env);
    const installId = "11111111-1111-4111-8111-111111111111";
    const res = await app.request("/v1/live-activities", {
      method: "POST",
      headers: authHeaders(),
      body: JSON.stringify(VALID),
    });
    expect(res.status).toBe(200);
    const body = (await res.json()) as { hookURL: string };
    expect(body).toEqual({
      hookURL: `https://relay.example.com/v1/hooks/${installId}/${hookToken(HOOK_SECRET, installId)}`,
    });
    expect(store.activities.size).toBe(1);
    const stored = [...store.activities.values()][0];
    expect(stored?.target).toEqual({ gitlab: { projectID: 1, pipelineID: 2 } });
    // No Git credential or host URL is ever kept.
    expect(Object.keys(stored ?? {}).sort()).toEqual(
      [
        "activityId",
        "attributes",
        "createdAt",
        "environment",
        "hookState",
        "id",
        "installId",
        "provider",
        "pushToken",
        "target",
      ].sort()
    );
  });

  it("ignores credentials a stale client might still send", async () => {
    const { env, store } = makeEnv();
    const app = createApp(env);
    const res = await app.request("/v1/live-activities", {
      method: "POST",
      headers: authHeaders(),
      body: JSON.stringify({ ...VALID, accessToken: "glpat-x", apiBaseURL: "https://gitlab.com/api/v4" }),
    });
    expect(res.status).toBe(200);
    expect(JSON.stringify([...store.activities.values()])).not.toContain("glpat-x");
  });

  it("rejects a wrong secret after first use", async () => {
    const { env } = makeEnv();
    const app = createApp(env);
    await app.request("/v1/live-activities", {
      method: "POST",
      headers: authHeaders(),
      body: JSON.stringify(VALID),
    });
    const res = await app.request("/v1/live-activities", {
      method: "POST",
      headers: authHeaders(undefined, "wrong"),
      body: JSON.stringify(VALID),
    });
    expect(res.status).toBe(401);
  });

  it("rejects invalid providers / targets", async () => {
    const { env } = makeEnv();
    const app = createApp(env);
    for (const body of [
      { ...VALID, provider: "sourcehut" },
      { ...VALID, target: {} },
      { ...VALID, target: { gitlab: { projectID: 1 }, github: { owner: "a", repo: "b", runID: 1 } } },
      { ...VALID, pushToken: "short" },
    ]) {
      const res = await app.request("/v1/live-activities", {
        method: "POST",
        headers: authHeaders(),
        body: JSON.stringify(body),
      });
      expect(res.status).toBe(400);
    }
  });

  it("Bitbucket target validates and stores", async () => {
    const { env, store } = makeEnv();
    const app = createApp(env);
    const res = await app.request("/v1/live-activities", {
      method: "POST",
      headers: authHeaders("22222222-2222-4222-8222-222222222222"),
      body: JSON.stringify({
        ...VALID,
        provider: "bitbucket",
        target: { bitbucket: { workspace: "w", repoSlug: "r", pipelineUUID: "{uuid}" } },
      }),
    });
    expect(res.status).toBe(200);
    const stored = [...store.activities.values()][0] as { provider: string };
    expect(stored.provider).toBe("bitbucket");
  });

  it("re-registering keeps the same hook URL and the accumulated state", async () => {
    const { env, store } = makeEnv();
    const app = createApp(env);
    const register = () =>
      app.request("/v1/live-activities", {
        method: "POST",
        headers: authHeaders(),
        body: JSON.stringify(VALID),
      });
    const t1 = ((await (await register()).json()) as { hookURL: string }).hookURL;
    const createdAt = [...store.activities.values()][0]?.createdAt;
    const t2 = ((await (await app.request("/v1/live-activities", {
      method: "POST",
      headers: authHeaders(),
      body: JSON.stringify({ ...VALID, pushToken: "b".repeat(64) }),
    })).json()) as { hookURL: string }).hookURL;
    expect(t2).toBe(t1);
    expect(store.activities.size).toBe(1);
    expect([...store.activities.values()][0]?.pushToken).toBe("b".repeat(64));
    expect([...store.activities.values()][0]?.createdAt).toBe(createdAt);
  });

  it("different installs get different hook tokens", async () => {
    const { env } = makeEnv();
    const app = createApp(env);
    const urls: string[] = [];
    for (const id of ["11111111-1111-4111-8111-111111111111", "22222222-2222-4222-8222-222222222222"]) {
      const res = await app.request("/v1/live-activities", {
        method: "POST",
        headers: authHeaders(id),
        body: JSON.stringify(VALID),
      });
      urls.push(((await res.json()) as { hookURL: string }).hookURL.split("/").pop() ?? "");
    }
    expect(urls[0]).not.toBe(urls[1]);
  });
});

describe("DELETE /v1/live-activities/:id", () => {
  it("removes only the caller's row", async () => {
    const { env, store } = makeEnv();
    const app = createApp(env);
    await app.request("/v1/live-activities", {
      method: "POST",
      headers: authHeaders(),
      body: JSON.stringify(VALID),
    });
    const res = await app.request("/v1/live-activities/act-1", {
      method: "DELETE",
      headers: authHeaders("99999999-9999-4999-8999-999999999999"),
    });
    expect(res.status).toBe(204);
    expect(store.activities.size).toBe(1); // other install cannot touch it

    const own = await app.request("/v1/live-activities/act-1", {
      method: "DELETE",
      headers: authHeaders(),
    });
    expect(own.status).toBe(204);
    expect(store.activities.size).toBe(0);
  });

  it("answers 204 for unknown ids", async () => {
    const { env } = makeEnv();
    const app = createApp(env);
    const res = await app.request("/v1/live-activities/nope", {
      method: "DELETE",
      headers: authHeaders(),
    });
    expect(res.status).toBe(204);
  });
});

describe("GET /healthz", () => {
  it("answers without auth", async () => {
    const { env } = makeEnv();
    const app = createApp(env);
    const res = await app.request("/healthz");
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ ok: true });
  });
});

// The same files are encoded by the app in
// GitMobileTests/Core/Relay/RelayRegistrationFixtureTests.swift: a drift in
// key names or nesting on either side fails one of the two suites.
describe("register fixtures shared with the app", () => {
  for (const name of ["gitlab", "github"]) {
    it(`accepts the ${name} registration the app sends`, async () => {
      const { env } = makeEnv();
      const app = createApp(env);
      const body = readFileSync(
        new URL(`../fixtures/register/${name}.json`, import.meta.url),
        "utf8"
      );
      const res = await app.request("/v1/live-activities", {
        method: "POST",
        headers: authHeaders(),
        body,
      });
      expect(res.status).toBe(200);
    });
  }
});
