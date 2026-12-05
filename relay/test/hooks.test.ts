import { beforeEach, describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { createApp } from "../src/app.js";
import { MemoryStore } from "../src/store.js";
import { createFanout, type LiveSubscription } from "../src/fanout.js";
import { sha256, verifyGitHubSignature, verifyGitLabToken } from "../src/signing.js";
import {
  FakeApns,
  HOOK_SECRET,
  INSTALL_ID,
  githubSignature,
  installToken,
} from "./helpers.js";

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

async function seed(provider: "gitlab" | "github", target: Record<string, unknown>, activityId = "act-1") {
  await store.ensureInstall(INSTALL_ID, sha256("secret"));
  await store.upsertActivity({
    installId: INSTALL_ID,
    activityId,
    pushToken: "a".repeat(64),
    environment: "sandbox",
    provider,
    target,
    attributes: {},
  });
}

const gitlabTarget = { gitlab: { projectID: 7, pipelineID: 31 } };
const githubTarget = { github: { owner: "Acme", repo: "web", runID: 9001 } };

function gitlabBody(name: string): string {
  return readFileSync(join(FIXTURES, "webhooks", "gitlab", `${name}.json`), "utf8");
}

function postGitLab(body: string, over: { token?: string; event?: string; path?: string } = {}) {
  return app.request(over.path ?? HOOK_PATH, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "X-Gitlab-Event": over.event ?? "Pipeline Hook",
      "X-Gitlab-Token": over.token ?? installToken(),
    },
    body,
  });
}

function postGitHub(
  event: string,
  body: string,
  over: { secret?: string; path?: string; signature?: string } = {}
) {
  return app.request(over.path ?? HOOK_PATH, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "X-GitHub-Event": event,
      "X-Hub-Signature-256":
        over.signature ?? githubSignature(body, over.secret ?? installToken()),
    },
    body,
  });
}

function ghFixture(scenario: string, file: string): { event: string; body: string } {
  const body = readFileSync(join(FIXTURES, "webhooks", "github", scenario, file), "utf8");
  return { event: file.split("-")[1] as string, body };
}

describe("signature checks", () => {
  it("GitLab token compares exactly", () => {
    expect(verifyGitLabToken("abc", "abc")).toBe(true);
    expect(verifyGitLabToken("abd", "abc")).toBe(false);
    expect(verifyGitLabToken("abcd", "abc")).toBe(false);
    expect(verifyGitLabToken(undefined, "abc")).toBe(false);
  });

  it("GitHub HMAC covers the raw body", () => {
    const body = Buffer.from('{"a":1}');
    const sig = githubSignature('{"a":1}', "k");
    expect(verifyGitHubSignature(sig, body, "k")).toBe(true);
    expect(verifyGitHubSignature(sig, Buffer.from('{"a":2}'), "k")).toBe(false);
    expect(verifyGitHubSignature(sig, body, "other")).toBe(false);
    expect(verifyGitHubSignature(sig.replace("sha256=", ""), body, "k")).toBe(false);
    expect(verifyGitHubSignature(undefined, body, "k")).toBe(false);
  });
});

describe("GitLab Pipeline Hook", () => {
  it("a valid hook pushes an update and keeps the row", async () => {
    await seed("gitlab", gitlabTarget);
    const res = await postGitLab(gitlabBody("running-progress"));
    expect(res.status).toBe(204);
    expect(apns.sent).toHaveLength(1);
    expect(apns.sent[0]).toMatchObject({ event: "update", priority: 10, activityId: "act-1" });
    expect(apns.sent[0]?.contentState.status).toBe("running");
    expect(store.activities.size).toBe(1);
  });

  it("an unchanged state is not pushed twice; progress-only gets priority 5", async () => {
    await seed("gitlab", gitlabTarget);
    await postGitLab(gitlabBody("running-progress"));
    await postGitLab(gitlabBody("running-progress"));
    expect(apns.sent).toHaveLength(1);

    // A job in a hidden (9th+) stage changes the totals only.
    await seed("gitlab", { gitlab: { projectID: 7, pipelineID: 32 } }, "act-2");
    const many = JSON.parse(gitlabBody("more-than-8-stages")) as {
      object_attributes: { id: number };
      builds: Array<Record<string, unknown>>;
    };
    many.object_attributes.id = 32;
    await postGitLab(JSON.stringify(many));
    many.builds.push({ id: 4000, stage: "stage10", name: "extra", status: "created" });
    await postGitLab(JSON.stringify(many));
    const act2 = apns.sent.filter((m) => m.activityId === "act-2");
    expect(act2.map((m) => m.priority)).toEqual([10, 5]);
  });

  it("a final status sends end and deletes the row", async () => {
    await seed("gitlab", gitlabTarget);
    await postGitLab(gitlabBody("passed-all-stages"));
    expect(apns.sent).toHaveLength(1);
    expect(apns.sent[0]).toMatchObject({ event: "end", priority: 10 });
    expect(apns.sent[0]?.contentState.status).toBe("passed");
    expect(store.activities.size).toBe(0);
  });

  it("matches on project id and pipeline id", async () => {
    await seed("gitlab", { gitlab: { projectID: 7, pipelineID: 99 } }, "other-pipeline");
    await seed("gitlab", { gitlab: { projectID: 8, pipelineID: 31 } }, "other-project");
    await seed("github", githubTarget, "gh");
    await postGitLab(gitlabBody("running-progress"));
    expect(apns.sent).toHaveLength(0);
    await seed("gitlab", gitlabTarget, "match");
    await postGitLab(gitlabBody("running-progress"));
    expect(apns.sent.map((m) => m.activityId)).toEqual(["match"]);
  });

  it("wrong or missing token, wrong path, garbage: 204 and no effect", async () => {
    await seed("gitlab", gitlabTarget);
    const body = gitlabBody("passed-all-stages");
    const cases = [
      await postGitLab(body, { token: "nope" }),
      await postGitLab(body, { path: `/v1/hooks/${INSTALL_ID}/wrong` }),
      await postGitLab(body, { path: `/v1/hooks/99999999-9999-4999-8999-999999999999/${installToken()}` }),
      await postGitLab("not json"),
      await postGitLab("{}"),
      await postGitLab(body, { event: "Push Hook" }),
      await app.request(HOOK_PATH, { method: "POST", body }),
    ];
    for (const res of cases) expect(res.status).toBe(204);
    expect(apns.sent).toHaveLength(0);
    expect(store.activities.size).toBe(1);
  });

  it("a token derived for another install does not authorize this one", async () => {
    await seed("gitlab", gitlabTarget);
    const other = "22222222-2222-4222-8222-222222222222";
    const res = await postGitLab(gitlabBody("passed-all-stages"), {
      token: installToken(other),
    });
    expect(res.status).toBe(204);
    expect(apns.sent).toHaveLength(0);
  });

  it("a stale push token (410) drops the row", async () => {
    await seed("gitlab", gitlabTarget);
    apns.unregistered = true;
    await postGitLab(gitlabBody("running-progress"));
    expect(store.activities.size).toBe(0);
  });

  it("expired rows are ignored", async () => {
    await seed("gitlab", gitlabTarget);
    const late = createApp({
      store,
      apns: apns.asClient(),
      now: () => new Date(NOW.getTime() + 25 * 60 * 60 * 1000),
      hookSecret: HOOK_SECRET,
      publicBaseURL: "https://relay.example.com",
      log: () => {},
    });
    await late.request(HOOK_PATH, {
      method: "POST",
      headers: { "X-Gitlab-Event": "Pipeline Hook", "X-Gitlab-Token": installToken() },
      body: gitlabBody("running-progress"),
    });
    expect(apns.sent).toHaveLength(0);
  });
});

describe("GitHub workflow_run / workflow_job hooks", () => {
  const steps = [
    "01-workflow_run-in_progress.json",
    "02-workflow_job-queued.json",
    "03-workflow_job-in_progress.json",
    "04-workflow_job-completed.json",
    "05-workflow_job-in_progress.json",
    "06-workflow_job-queued.json",
    "07-workflow_job-completed.json",
    "08-workflow_job-completed.json",
    "09-workflow_run-completed.json",
  ];

  async function replay(count: number) {
    for (const file of steps.slice(0, count)) {
      const { event, body } = ghFixture("jobs-in-parts", file);
      const res = await postGitHub(event, body);
      expect(res.status).toBe(204);
    }
  }

  it("accumulates jobs across events and ends when the run completes", async () => {
    await seed("github", githubTarget);
    await replay(6);
    const mid = apns.sent.at(-1);
    expect(mid?.event).toBe("update");
    expect(JSON.stringify(mid?.contentState, null, 2)).toBe(
      readFileSync(join(FIXTURES, "content-state", "github-jobs-partial.json"), "utf8").trimEnd()
    );
    expect(store.activities.size).toBe(1);

    await replay(9);
    const last = apns.sent.at(-1);
    expect(last?.event).toBe("end");
    expect(last?.contentState.status).toBe("passed");
    expect(store.activities.size).toBe(0);
  });

  it("the job state lives on the row and dies with it", async () => {
    await seed("github", githubTarget);
    await replay(4);
    const row = [...store.activities.values()][0];
    expect(Object.keys(row?.hookState.jobs ?? {})).toEqual(["1"]);
    expect(await store.deleteExpired(new Date(NOW.getTime() + 25 * 60 * 60 * 1000))).toBe(1);
    expect(store.activities.size).toBe(0);
  });

  it("matches owner/repo case-insensitively and by run id only", async () => {
    await seed("github", { github: { owner: "acme", repo: "WEB", runID: 1234 } }, "wrong-run");
    await seed("github", githubTarget, "right-run");
    await replay(2);
    expect(apns.sent.map((m) => m.activityId)).toEqual(["right-run", "right-run"]);
  });

  it("bad signature, wrong secret, tampered body: 204 and no effect", async () => {
    await seed("github", githubTarget);
    const { event, body } = ghFixture("jobs-in-parts", steps[0] as string);
    const cases = [
      await postGitHub(event, body, { secret: "not-the-token" }),
      await postGitHub(event, body, { signature: "sha256=00" }),
      await postGitHub(event, body, { path: `/v1/hooks/${INSTALL_ID}/wrong` }),
      await app.request(HOOK_PATH, {
        method: "POST",
        headers: { "X-GitHub-Event": event },
        body,
      }),
    ];
    // signed over the original body, delivered tampered
    cases.push(await app.request(HOOK_PATH, {
      method: "POST",
      headers: { "X-GitHub-Event": event, "X-Hub-Signature-256": githubSignature(body, installToken()) },
      body: body + " ",
    }));
    for (const res of cases) expect(res.status).toBe(204);
    expect(apns.sent).toHaveLength(0);
    expect(Object.keys([...store.activities.values()][0]?.hookState.jobs ?? {})).toEqual([]);
    expect([...store.activities.values()][0]?.hookState.run).toBeUndefined();
  });

  it("ping and unrelated events are ignored", async () => {
    await seed("github", githubTarget);
    const res = await postGitHub("ping", JSON.stringify({ zen: "Keep it logically awesome." }));
    expect(res.status).toBe(204);
    const push = await postGitHub("push", JSON.stringify({ repository: { full_name: "Acme/web" } }));
    expect(push.status).toBe(204);
    expect(apns.sent).toHaveLength(0);
  });

  it("jobs of runs nobody tracks are not stored", async () => {
    await seed("github", { github: { owner: "acme", repo: "web", runID: 1 } });
    await replay(4);
    const row = [...store.activities.values()][0];
    expect(row?.hookState.jobs).toEqual({});
    expect(apns.sent).toHaveLength(0);
  });
});

describe("live events fanout", () => {
  let received: Array<{ installId: string; id: number; kind: string }>;

  beforeEach(() => {
    received = [];
  });

  function appWithFanout(): ReturnType<typeof createApp> {
    const fanout = createFanout();
    fanout.subscribe((installId, event) =>
      received.push({ installId, id: event.id, kind: event.kind })
    );
    return createApp({
      store,
      apns: apns.asClient(),
      now: () => NOW,
      hookSecret: HOOK_SECRET,
      publicBaseURL: "https://relay.example.com",
      log: (line) => lines.push(line),
      fanout,
    });
  }

  it("every accepted verified delivery is stored with rising ids", async () => {
    await seed("gitlab", gitlabTarget);
    const fanApp = appWithFanout();
    await fanApp.request(HOOK_PATH, {
      method: "POST",
      headers: { "X-Gitlab-Event": "Pipeline Hook", "X-Gitlab-Token": installToken() },
      body: gitlabBody("running-progress"),
    });
    await fanApp.request(HOOK_PATH, {
      method: "POST",
      headers: { "X-Gitlab-Event": "Pipeline Hook", "X-Gitlab-Token": installToken() },
      body: gitlabBody("passed-all-stages"),
    });
    const events = [...store.events.values()].sort((a, b) => a.id - b.id);
    expect(events.map((e) => e.id)).toEqual([1, 2]);
    expect(events[0]?.envelope).toMatchObject({
      kind: "pipeline",
      provider: "gitlab",
      project: "gitlab:7",
      action: "running",
    });
    expect(events[1]?.envelope.action).toBe("success");
  });

  it("dispatches only to matching live-events subscriptions", async () => {
    await seed("gitlab", gitlabTarget);
    await store.replaceEventSubscriptions(INSTALL_ID, [
      {
        provider: "gitlab",
        target: { gitlab: { projectID: 8 } },
        ref: null,
        kinds: null,
      },
      {
        provider: "gitlab",
        target: { gitlab: { projectID: 7 } },
        ref: "release", // the hook targets main → no match
        kinds: null,
      },
      {
        provider: "gitlab",
        target: { gitlab: { projectID: 7 } },
        ref: null,
        kinds: ["pipeline"],
      },
      {
        provider: "github",
        target: { github: { owner: "acme", repo: "web" } },
        ref: null,
        kinds: null,
      },
    ] satisfies LiveSubscription[]);
    await appWithFanout().request(HOOK_PATH, {
      method: "POST",
      headers: { "X-Gitlab-Event": "Pipeline Hook", "X-Gitlab-Token": installToken() },
      body: gitlabBody("running-progress"),
    });
    expect(received).toEqual([{ installId: INSTALL_ID, id: 1, kind: "pipeline" }]);
    expect(lines.find((l) => l.startsWith("event "))).toMatch(/subscribers=1/);
  });

  it("no subscription: the event is stored, nothing is dispatched", async () => {
    await seed("gitlab", gitlabTarget);
    await appWithFanout().request(HOOK_PATH, {
      method: "POST",
      headers: { "X-Gitlab-Event": "Pipeline Hook", "X-Gitlab-Token": installToken() },
      body: gitlabBody("running-progress"),
    });
    expect([...store.events.values()]).toHaveLength(1);
    expect(received).toEqual([]);
    expect(lines.find((l) => l.startsWith("event "))).toMatch(/subscribers=0/);
  });

  it("an unverified delivery (bad token) stores and dispatches nothing", async () => {
    await seed("gitlab", gitlabTarget);
    await store.replaceEventSubscriptions(INSTALL_ID, [
      { provider: "gitlab", target: { gitlab: { projectID: 7 } }, ref: null, kinds: null },
    ]);
    await appWithFanout().request(HOOK_PATH, {
      method: "POST",
      headers: { "X-Gitlab-Event": "Pipeline Hook", "X-Gitlab-Token": "nope" },
      body: gitlabBody("running-progress"),
    });
    expect(store.events.size).toBe(0);
    expect(received).toEqual([]);
  });

  it("push-to-start behavior is unchanged by the fanout path", async () => {
    // No live subscriptions at all, the APNs update still goes out.
    await seed("gitlab", gitlabTarget);
    await appWithFanout().request(HOOK_PATH, {
      method: "POST",
      headers: { "X-Gitlab-Event": "Pipeline Hook", "X-Gitlab-Token": installToken() },
      body: gitlabBody("running-progress"),
    });
    expect(apns.sent).toHaveLength(1);
    expect(apns.sent[0]?.contentState.status).toBe("running");
  });
});
