import { beforeEach, describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { createApp } from "../src/app.js";
import { MemoryStore } from "../src/store.js";
import { sha256 } from "../src/signing.js";
import { FakeApns, HOOK_SECRET, INSTALL_ID, githubSignature, installToken } from "./helpers.js";

const FIXTURES = join(import.meta.dirname, "..", "fixtures");
const NOW = new Date("2026-06-01T12:00:00Z");
const HOOK_PATH = `/v1/hooks/${INSTALL_ID}/${installToken()}`;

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

function startRegistration(body: unknown) {
  return app.request("/v1/push-to-start", {
    method: "POST",
    headers: {
      "X-Install-Id": INSTALL_ID,
      Authorization: "Bearer secret",
      "Content-Type": "application/json",
    },
    body: JSON.stringify(body),
  });
}

const GITLAB_SUBSCRIPTIONS = [
  { provider: "gitlab", target: { gitlab: { projectID: 7 } }, ref: null },
];

function postGitLab(bodyText: string) {
  return app.request(HOOK_PATH, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "X-Gitlab-Event": "Pipeline Hook",
      "X-Gitlab-Token": installToken(),
    },
    body: bodyText,
  });
}

function postGitHub(event: string, bodyText: string) {
  return app.request(HOOK_PATH, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "X-GitHub-Event": event,
      "X-Hub-Signature-256": githubSignature(bodyText, installToken()),
    },
    body: bodyText,
  });
}

const fixture = (name: string) =>
  readFileSync(join(FIXTURES, `${name}.json`), "utf8");

const gitlabHook = (name: string) =>
  readFileSync(join(FIXTURES, "webhooks", "gitlab", `${name}.json`), "utf8");

describe("POST /v1/push-to-start", () => {
  it("stores token and subscriptions, answers with the hook URL", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    const res = await startRegistration(JSON.parse(fixture("push-to-start/register-gitlab")));
    expect(res.status).toBe(200);
    const body = (await res.json()) as { hookURL: string };
    expect(body.hookURL).toBe(
      `https://relay.example.com/v1/hooks/${INSTALL_ID}/${installToken()}`
    );
    const row = await store.startToken(INSTALL_ID, NOW);
    expect(row?.pushToken).toBe("ef".repeat(32));
    expect(row?.subscriptions).toHaveLength(2);
    expect(row?.subscriptions.every((s) => s.ref === null || typeof s.ref === "string")).toBe(true);
  });

  it("a replacement replaces the whole list and refreshes the TTL anchor", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({ pushToken: "a".repeat(64), environment: "sandbox", subscriptions: GITLAB_SUBSCRIPTIONS });
    const later = new Date(NOW.getTime() + 60_000);
    // The app's clock moved on; the store refresh keeps the TTL anchor fresh.
    store.clock = () => later;
    await startRegistration({ pushToken: "b".repeat(64), environment: "sandbox", subscriptions: [] });
    const row = await store.startToken(INSTALL_ID, later);
    expect(row?.pushToken).toBe("b".repeat(64));
    expect(row?.subscriptions).toHaveLength(0);
    expect(row?.updatedAt?.getTime()).toBe(later.getTime());
  });

  it("rejects bad bodies with the reason", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    for (const body of [
      { pushToken: "short", environment: "sandbox", subscriptions: [] },
      { pushToken: "a".repeat(64), environment: "staging", subscriptions: [] },
      { pushToken: "a".repeat(64), environment: "sandbox", subscriptions: "nope" },
      { pushToken: "a".repeat(64), environment: "sandbox", subscriptions: [{ provider: "gitlab", target: { gitlab: { pipelineID: 1 } } }] },
      { pushToken: "a".repeat(64), environment: "sandbox", subscriptions: [{ provider: "gitlab", target: { gitlab: { projectID: 1 }, github: { owner: "a", repo: "b" } } }] },
      { pushToken: "a".repeat(64), environment: "sandbox", subscriptions: [{ provider: "gitlab", target: { gitlab: { projectID: 1 } }, ref: 5 }] },
    ]) {
      const res = await startRegistration(body);
      expect(res.status).toBe(400);
    }
    // a Git secret in a subscription is not stored even when the field is ignored
    const res = await startRegistration({
      pushToken: "a".repeat(64),
      environment: "sandbox",
      subscriptions: [{ provider: "gitlab", target: { gitlab: { projectID: 1 } }, accessToken: "glpat-x" }],
    });
    expect(res.status).toBe(200);
    expect(JSON.stringify(await store.startToken(INSTALL_ID, NOW))).not.toContain("glpat-x");
  });

  it("the registration fixtures the app sends are accepted", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    for (const name of ["register-gitlab", "register-github"]) {
      const res = await startRegistration(JSON.parse(fixture(`push-to-start/${name}`)));
      expect(res.status).toBe(200);
    }
  });

  it("DELETE removes the registration; unknown answers 204 too", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({ pushToken: "a".repeat(64), environment: "sandbox", subscriptions: [] });
    const res = await app.request("/v1/push-to-start", {
      method: "DELETE",
      headers: { "X-Install-Id": INSTALL_ID, Authorization: "Bearer secret" },
    });
    expect(res.status).toBe(204);
    expect(await store.startToken(INSTALL_ID, NOW)).toBeNull();

    const again = await app.request("/v1/push-to-start", {
      method: "DELETE",
      headers: { "X-Install-Id": INSTALL_ID, Authorization: "Bearer secret" },
    });
    expect(again.status).toBe(204);
  });

  it("requires the install identity", async () => {
    const res = await app.request("/v1/push-to-start", { method: "POST", body: "{}" });
    expect(res.status).toBe(401);
  });
});

describe("GitLab webhook starts a card", () => {
  it("a running pipeline of a subscribed project sends a start push", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({
      pushToken: "e".repeat(64),
      environment: "sandbox",
      subscriptions: GITLAB_SUBSCRIPTIONS,
    });
    const res = await postGitLab(gitlabHook("running-progress"));
    expect(res.status).toBe(204);
    expect(apns.sent).toHaveLength(1);
    const push = apns.sent[0] as unknown as {
      activityId?: string;
      attributesType?: string;
    };
    // A start carries no activity id — the activity does not exist yet.
    expect(push.activityId).toBeUndefined();
    expect(push.attributesType).toBe("PipelineActivityAttributes");
  });

  it("the payload matches the shared start golden", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({
      pushToken: "e".repeat(64),
      environment: "sandbox",
      subscriptions: [{ provider: "gitlab", target: { gitlab: { projectID: 7 } }, ref: null }],
    });
    await postGitLab(gitlabHook("running-first-stage"));
    expect(apns.sent).toHaveLength(1);
    // Build the same payload the client built and compare with the fixture.
    const { buildStartPayload } = await import("../src/apns.js");
    const golden = JSON.parse(fixture("push-to-start/start-gitlab"));
    const msg = apns.sent[0] as unknown as Record<string, unknown>;
    const built = buildStartPayload(msg as never);
    expect(JSON.stringify(built)).toBe(JSON.stringify(golden));
  });

  it("the same pipeline is not started twice; a different one is", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({
      pushToken: "e".repeat(64),
      environment: "sandbox",
      subscriptions: GITLAB_SUBSCRIPTIONS,
    });
    await postGitLab(gitlabHook("running-progress"));
    await postGitLab(gitlabHook("running-progress"));
    expect(apns.sent).toHaveLength(1);

    const again = JSON.parse(gitlabHook("running-progress")) as {
      object_attributes: { id: number };
    };
    again.object_attributes.id = 77;
    await postGitLab(JSON.stringify(again));
    expect(apns.sent).toHaveLength(2);
  });

  it("an already-tracked pipeline does not get a second card", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({
      pushToken: "e".repeat(64),
      environment: "sandbox",
      subscriptions: GITLAB_SUBSCRIPTIONS,
    });
    // The pipeline is already tracked via a registered activity row.
    await store.upsertActivity({
      installId: INSTALL_ID,
      activityId: "tracked",
      pushToken: "d".repeat(64),
      environment: "sandbox",
      provider: "gitlab",
      target: { gitlab: { projectID: 7, pipelineID: 31 } },
      attributes: { projectPath: "acme/web", ref: "main", pipelineNumber: 3 },
    });
    await postGitLab(gitlabHook("running-progress")); // pipeline id 31
    // Only the regular update push to the tracked card — no start push.
    expect(apns.sent).toHaveLength(1);
    expect((apns.sent[0] as { activityId?: string }).activityId).toBe("tracked");
    // An untracked pipeline of the same project still starts a card.
    const fresh = JSON.parse(gitlabHook("running-progress")) as {
      object_attributes: { id: number };
    };
    fresh.object_attributes.id = 43;
    await postGitLab(JSON.stringify(fresh));
    expect(apns.sent).toHaveLength(2);
    expect(
      (apns.sent[1] as { attributesType?: string }).attributesType
    ).toBe("PipelineActivityAttributes");
    expect(apns.sent[1]).not.toHaveProperty("activityId");
  });

  it("a ref-filtered subscription only starts that ref", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({
      pushToken: "e".repeat(64),
      environment: "sandbox",
      subscriptions: [{ provider: "gitlab", target: { gitlab: { projectID: 7 } }, ref: "release" }],
    });
    await postGitLab(gitlabHook("running-progress")); // ref main
    expect(apns.sent).toHaveLength(0);
  });

  it("a terminal first event starts nothing", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({
      pushToken: "e".repeat(64),
      environment: "sandbox",
      subscriptions: GITLAB_SUBSCRIPTIONS,
    });
    await postGitLab(gitlabHook("passed-all-stages"));
    expect(apns.sent).toHaveLength(0);
    expect(await store.startToken(INSTALL_ID, NOW)).not.toBeNull();
  });

  it("a dead push-to-start token (410) drops the registration", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({
      pushToken: "e".repeat(64),
      environment: "sandbox",
      subscriptions: GITLAB_SUBSCRIPTIONS,
    });
    apns.unregistered = true;
    await postGitLab(gitlabHook("running-progress"));
    expect(await store.startToken(INSTALL_ID, NOW)).toBeNull();
  });

  it("expired registrations are ignored by the hook", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({
      pushToken: "e".repeat(64),
      environment: "sandbox",
      subscriptions: GITLAB_SUBSCRIPTIONS,
    });
    const late = createApp({
      store,
      apns: apns.asClient(),
      now: () => new Date(NOW.getTime() + 8 * 24 * 60 * 60 * 1000),
      hookSecret: HOOK_SECRET,
      publicBaseURL: "https://relay.example.com",
      log: () => {},
    });
    await late.request(HOOK_PATH, {
      method: "POST",
      headers: { "X-Gitlab-Event": "Pipeline Hook", "X-Gitlab-Token": installToken() },
      body: gitlabHook("running-progress"),
    });
    expect(apns.sent).toHaveLength(0);
  });
});

describe("GitHub workflow_run starts a card", () => {
  it("requested/in_progress on a subscribed repo sends a start payload", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({
      pushToken: "e".repeat(64),
      environment: "production",
      subscriptions: [
        { provider: "github", target: { github: { owner: "acme", repo: "web" } }, ref: null },
      ],
    });
    const body = readFileSync(
      join(FIXTURES, "webhooks", "github", "jobs-in-parts", "01-workflow_run-in_progress.json"),
      "utf8"
    );
    const res = await postGitHub("workflow_run", body);
    expect(res.status).toBe(204);
    expect(apns.sent).toHaveLength(1);

    const { buildStartPayload } = await import("../src/apns.js");
    const golden = JSON.parse(fixture("push-to-start/start-github"));
    const built = buildStartPayload(apns.sent[0] as never);
    expect(JSON.stringify(built)).toBe(JSON.stringify(golden));
  });

  it("other branches and other repos start nothing", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({
      pushToken: "e".repeat(64),
      environment: "production",
      subscriptions: [
        { provider: "github", target: { github: { owner: "acme", repo: "web" } }, ref: "release" },
      ],
    });
    const body = readFileSync(
      join(FIXTURES, "webhooks", "github", "jobs-in-parts", "01-workflow_run-in_progress.json"),
      "utf8"
    );
    await postGitHub("workflow_run", body); // head_branch main
    expect(apns.sent).toHaveLength(0);
    const completed = readFileSync(
      join(FIXTURES, "webhooks", "github", "failed", "04-workflow_run-completed.json"),
      "utf8"
    );
    await postGitHub("workflow_run", completed);
    expect(apns.sent).toHaveLength(0);
  });
});

describe("push-to-start log", () => {
  it("logs start outcomes without any secret", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({
      pushToken: "e".repeat(64),
      environment: "sandbox",
      subscriptions: GITLAB_SUBSCRIPTIONS,
    });
    await postGitLab(gitlabHook("running-progress"));
    apns.sendStart = async () => {
      throw new Error(`boom ${"e".repeat(64)}`);
    };
    const again = JSON.parse(gitlabHook("running-progress")) as {
      object_attributes: { id: number };
    };
    again.object_attributes.id = 88;
    await postGitLab(JSON.stringify(again));

    const start = lines.filter((l) => l.startsWith("start "));
    expect(start).toHaveLength(2);
    expect(start[0]).toContain("status=200");
    expect(start[1]).toContain("failed error=Error");
    const all = lines.join("\n");
    expect(all).not.toContain("e".repeat(64));
    expect(all).not.toContain(installToken());
    expect(all).not.toContain("secret");
  });

  it("the start ttl sweep reports its deletions", async () => {
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    await startRegistration({ pushToken: "e".repeat(64), environment: "sandbox", subscriptions: GITLAB_SUBSCRIPTIONS });
    expect(await store.deleteExpiredStartTokens(NOW)).toBe(0);
    expect(
      await store.deleteExpiredStartTokens(new Date(NOW.getTime() + 8 * 24 * 60 * 60 * 1000))
    ).toBe(1);
  });
});
