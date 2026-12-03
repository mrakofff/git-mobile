import { readFileSync } from "node:fs";
import { join } from "node:path";
import { beforeEach, describe, expect, it } from "vitest";
import { createApp } from "../src/app.js";
import { redactPath } from "../src/logger.js";
import { startSweeper } from "../src/sweeper.js";
import { MemoryStore } from "../src/store.js";
import { sha256 } from "../src/signing.js";
import { FakeApns, HOOK_SECRET, INSTALL_ID, installToken } from "./helpers.js";

const NOW = new Date("2026-06-01T12:00:00Z");
const TOKEN = installToken();
const HOOK_PATH = `/v1/hooks/${INSTALL_ID}/${TOKEN}`;
const BEARER = "super-secret-bearer";
const PUSH_TOKEN = "abcdef0123456789".repeat(4);

let store: MemoryStore;
let apns: FakeApns;
let lines: string[];
let app: ReturnType<typeof createApp>;

beforeEach(() => {
  lines = [];
  store = new MemoryStore();
  store.clock = () => NOW;
  apns = new FakeApns();
  app = createApp({
    store,
    apns: apns.asClient(),
    now: () => NOW,
    hookSecret: HOOK_SECRET,
    publicBaseURL: "https://relay.example.com",
    log: (line) => lines.push(line),
  });
});

const REGISTER = {
  activityId: "act-1",
  pushToken: PUSH_TOKEN,
  environment: "sandbox",
  provider: "gitlab",
  target: { gitlab: { projectID: 7, pipelineID: 31 } },
  attributes: {},
};

function register(body: unknown) {
  return app.request("/v1/live-activities", {
    method: "POST",
    headers: {
      "X-Install-Id": INSTALL_ID,
      Authorization: `Bearer ${BEARER}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(body),
  });
}

function postHook(event: string | null, body: string, token = TOKEN) {
  const headers: Record<string, string> = { "Content-Type": "application/json" };
  if (event) {
    headers["X-Gitlab-Event"] = event;
    headers["X-Gitlab-Token"] = token;
  }
  return app.request(HOOK_PATH, { method: "POST", headers, body });
}

const fixture = (name: string) =>
  readFileSync(join(import.meta.dirname, "..", "fixtures", "webhooks", "gitlab", `${name}.json`), "utf8");

async function seed() {
  await store.ensureInstall(INSTALL_ID, sha256("secret"));
  await store.upsertActivity({ ...REGISTER, installId: INSTALL_ID, environment: "sandbox", provider: "gitlab" } as never);
}

const outcomes = () => lines.filter((l) => l.startsWith("hook ")).map((l) => /outcome=(\S+)/.exec(l)?.[1]);

describe("request log", () => {
  it("redacts the hook token and trims the install id", () => {
    expect(redactPath(`/v1/hooks/${INSTALL_ID}/${TOKEN}`)).toBe("/v1/hooks/11111111/***");
    expect(redactPath(`/v1/hooks/${INSTALL_ID}/${TOKEN}/extra`)).toBe("/v1/hooks/11111111/***");
    expect(redactPath("/healthz")).toBe("/healthz");
  });

  it("logs method, path, status and duration in one line", async () => {
    await app.request("/healthz");
    expect(lines).toHaveLength(1);
    expect(lines[0]).toMatch(/^req GET \/healthz 200 \d+ms$/);
  });
});

describe("registration log", () => {
  it("logs new/updated with provider and environment", async () => {
    await register(REGISTER);
    await register(REGISTER);
    const reg = lines.filter((l) => l.startsWith("register"));
    expect(reg).toEqual([
      "register install=11111111 provider=gitlab env=sandbox new",
      "register install=11111111 provider=gitlab env=sandbox updated",
    ]);
  });

  it("logs the validation reason on 400 without the body", async () => {
    await register({ ...REGISTER, pushToken: "zz" });
    expect(lines).toContain("register install=11111111 rejected=400 reason=invalid_pushToken");
  });
});

describe("hook outcome log", () => {
  it("names each drop reason", async () => {
    await seed();
    await postHook("Pipeline Hook", fixture("running-progress"), "nope");
    await app.request(`/v1/hooks/${INSTALL_ID}/wrong`, { method: "POST", body: "{}" });
    await postHook(null, "{}");
    await postHook("Pipeline Hook", "not json");
    await postHook("Push Hook", "{}");
    expect(outcomes()).toEqual([
      "bad_signature",
      "bad_path_token",
      "no_event_header",
      "bad_json",
      "unknown_event",
    ]);
  });

  it("reports no_matching_row, delivered(n) and terminal(n)", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await postHook("Pipeline Hook", fixture("running-progress"));
    await seed();
    await postHook("Pipeline Hook", fixture("running-progress"));
    await postHook("Pipeline Hook", fixture("passed-all-stages"));
    expect(outcomes()).toEqual(["no_matching_row", "delivered(1)", "terminal(1)"]);
    expect(lines.filter((l) => l.startsWith("apns")).at(-1)).toContain("event=end");
  });
});

describe("apns log", () => {
  it("logs status, reason, apns-id and row deletion for a stale token", async () => {
    await seed();
    apns.send = async () => ({
      ok: false,
      unregistered: true,
      status: 410,
      reason: "Unregistered",
      apnsId: "AAAA-BBBB",
    });
    await postHook("Pipeline Hook", fixture("running-progress"));
    expect(lines).toContain(
      "apns install=11111111 event=update env=sandbox status=410 reason=Unregistered apns-id=AAAA-BBBB row=deleted"
    );
    expect(store.activities.size).toBe(0);
  });

  it("logs a transport failure by error name only", async () => {
    await seed();
    apns.send = async () => {
      throw new Error(`boom ${PUSH_TOKEN}`);
    };
    await postHook("Pipeline Hook", fixture("running-progress"));
    expect(lines).toContain("apns install=11111111 event=update env=sandbox failed error=Error");
  });
});

describe("sweeper log", () => {
  it("logs how many rows the TTL sweep removed", async () => {
    await seed();
    const out: string[] = [];
    const stop = startSweeper(store, () => new Date(NOW.getTime() + 25 * 3600_000), 5, (l) => out.push(l));
    await new Promise((r) => setTimeout(r, 30));
    stop();
    expect(out[0]).toBe("sweep ttl_deleted=1");
  });
});

describe("secrets never reach the log", () => {
  it("has no hook token, bearer, push token or full install id", async () => {
    await register(REGISTER);
    await register({ ...REGISTER, environment: "nope" });
    await app.request("/v1/live-activities/act-1", {
      method: "DELETE",
      headers: { "X-Install-Id": INSTALL_ID, Authorization: `Bearer ${BEARER}` },
    });
    await register(REGISTER);
    await postHook("Pipeline Hook", fixture("running-progress"));
    await postHook("Pipeline Hook", fixture("passed-all-stages"));
    await postHook("Pipeline Hook", fixture("running-progress"), "nope");
    apns.send = async () => {
      throw new Error(`boom ${PUSH_TOKEN} ${BEARER}`);
    };
    await register({ ...REGISTER, activityId: "act-2", target: { gitlab: { projectID: 7, pipelineID: 32 } } });
    await postHook("Pipeline Hook", fixture("running-progress"));

    const all = lines.join("\n");
    expect(lines.length).toBeGreaterThan(8);
    for (const secret of [TOKEN, BEARER, PUSH_TOKEN, INSTALL_ID, HOOK_SECRET]) {
      expect(all).not.toContain(secret);
    }
  });
});
