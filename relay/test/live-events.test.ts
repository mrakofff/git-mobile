import { beforeEach, describe, expect, it } from "vitest";
import { createApp } from "../src/app.js";
import { MemoryStore, EVENTS_RING, SUBSCRIPTION_TTL_MS, EVENT_TTL_MS } from "../src/store.js";
import type { EventEnvelope } from "../src/events.js";
import { sha256 } from "../src/signing.js";
import { HOOK_SECRET, INSTALL_ID } from "./helpers.js";

const NOW = new Date("2026-06-01T12:00:00Z");

let store: MemoryStore;

beforeEach(() => {
  store = new MemoryStore();
  store.clock = () => NOW;
});

const envelope: EventEnvelope = {
  kind: "pipeline",
  provider: "gitlab",
  project: "gitlab:7",
  entity: { id: 31, ref: "main" },
  action: "running",
  occurredAt: NOW.toISOString(),
  brief: { status: "running" },
};

const aDay = (n: number) => new Date(NOW.getTime() + n * 24 * 60 * 60 * 1000);

describe("appendEvent", () => {
  it("stamps monotonic per-install ids", async () => {
    for (let i = 1; i <= 3; i += 1) {
      const stored = await store.appendEvent(INSTALL_ID, { ...envelope, action: `a${i}` });
      expect(stored.id).toBe(i);
    }
    // Another install counts independently.
    await store.appendEvent("22222222-2222-4222-8222-222222222222", envelope);
    expect((await store.appendEvent(INSTALL_ID, envelope)).id).toBe(4);
  });

  it("keeps at most EVENTS_RING events per install", async () => {
    for (let i = 1; i <= EVENTS_RING + 5; i += 1) {
      await store.appendEvent(INSTALL_ID, { ...envelope, action: `a${i}` });
    }
    const all = await store.eventsAfter(INSTALL_ID, 0, NOW);
    expect(all).toHaveLength(EVENTS_RING);
    // The oldest were dropped, ids stay monotonic.
    expect(all[0]?.id).toBe(6);
    expect(all.at(-1)?.id).toBe(EVENTS_RING + 5);
  });
});

describe("events Ttl", () => {
  it("eventsAfter only serves non-expired events", async () => {
    await store.appendEvent(INSTALL_ID, envelope);
    const after = await store.eventsAfter(INSTALL_ID, 0, aDay(0.5));
    expect(after).toHaveLength(1);
    // The TTL anchor is the appended created_at, not occurred_at.
    expect(
      await store.eventsAfter(INSTALL_ID, 0, new Date(NOW.getTime() + EVENT_TTL_MS))
    ).toEqual([]);
  });

  it("the sweep counts and removes expired events", async () => {
    await store.appendEvent(INSTALL_ID, envelope);
    expect(await store.deleteExpiredEvents(aDay(0.5))).toBe(0);
    expect(await store.deleteExpiredEvents(aDay(1.1))).toBe(1);
    expect(await store.eventsAfter(INSTALL_ID, 0, aDay(2))).toEqual([]);
  });
});

describe("live-events subscriptions", () => {
  const sub = {
    provider: "gitlab" as const,
    target: { gitlab: { projectID: 7 } },
    ref: null,
    kinds: ["pipeline"] as EventEnvelope["kind"][],
  };

  it("a replace stores the list, normalizing ref", async () => {
    const created = await store.replaceEventSubscriptions(INSTALL_ID, [
      { ...sub, kinds: [] }, // an empty kind filter is the filter-off value
    ]);
    expect(created).toBe(true);
    const subs = await store.eventSubscriptions(INSTALL_ID, NOW);
    expect(subs).toEqual([{ ...sub, kinds: [] }]);
    // A second replace is a refresh, not a creation.
    expect(await store.replaceEventSubscriptions(INSTALL_ID, [])).toBe(false);
    expect(await store.eventSubscriptions(INSTALL_ID, NOW)).toEqual([]);
  });

  it("Deleting the subscriptions answers removed-then-absent", async () => {
    expect(await store.deleteEventSubscriptions(INSTALL_ID)).toBe(false);
    await store.replaceEventSubscriptions(INSTALL_ID, [sub]);
    expect(await store.deleteEventSubscriptions(INSTALL_ID)).toBe(true);
    expect(await store.deleteEventSubscriptions(INSTALL_ID)).toBe(false);
  });

  it("the subscription Ttl is 30 days from the last sync", async () => {
    store.clock = () => NOW;
    await store.replaceEventSubscriptions(INSTALL_ID, [sub]);
    expect(await store.eventSubscriptions(INSTALL_ID, aDay(29))).toHaveLength(1);
    expect(await store.eventSubscriptions(INSTALL_ID, aDay(30.5))).toEqual([]);
    // A re-registration refreshes the anchor: the sync happens later, so
    // the store clock moves before the re-registration.
    const later = aDay(15);
    store.clock = () => later;
    await store.replaceEventSubscriptions(INSTALL_ID, [sub]);
    expect(await store.eventSubscriptions(INSTALL_ID, aDay(30.5))).toHaveLength(1);
    // The sweep drops the expired list.
    expect(await store.deleteExpiredEventSubscriptions(aDay(45.1))).toBe(1);
    expect(await store.eventSubscriptions(INSTALL_ID, aDay(45.1))).toEqual([]);
  });

  it("the ttl constant is 30 days", () => {
    expect(SUBSCRIPTION_TTL_MS).toBe(30 * 24 * 60 * 60 * 1000);
  });
});

describe("push-to-start on the shared subscriptions table", () => {
  it("startToken reads the list that upsertStartToken wrote", async () => {
    await store.upsertStartToken({
      installId: INSTALL_ID,
      pushToken: "a".repeat(64),
      environment: "sandbox",
      subscriptions: [
        { provider: "gitlab", target: { gitlab: { projectID: 7 } }, ref: "main" },
      ],
    });
    const row = await store.startToken(INSTALL_ID, NOW);
    expect(row?.subscriptions).toEqual([
      { provider: "gitlab", target: { gitlab: { projectID: 7 } }, ref: "main" },
    ]);
    // Live-events subscriptions never leak into push-to-start.
    await store.replaceEventSubscriptions(INSTALL_ID, [
      { provider: "gitlab", target: { gitlab: { projectID: 9 } }, ref: null, kinds: null },
    ]);
    expect((await store.startToken(INSTALL_ID, NOW))?.subscriptions).toHaveLength(1);
    expect(await store.eventSubscriptions(INSTALL_ID, NOW)).toHaveLength(1);
  });

  it("deleteStartToken removes only the push_to_start purpose", async () => {
    await store.upsertStartToken({
      installId: INSTALL_ID,
      pushToken: "a".repeat(64),
      environment: "sandbox",
      subscriptions: [],
    });
    await store.replaceEventSubscriptions(INSTALL_ID, [{ ...{ provider: "gitlab" }, target: { gitlab: { projectID: 7 } }, ref: null, kinds: null }]);
    await store.deleteStartToken(INSTALL_ID);
    expect(await store.startToken(INSTALL_ID, NOW)).toBeNull();
    expect(await store.eventSubscriptions(INSTALL_ID, NOW)).toHaveLength(1);
  });

  it("expired push-to-start rows drop their subscriptions too", async () => {
    await store.upsertStartToken({
      installId: INSTALL_ID,
      pushToken: "a".repeat(64),
      environment: "sandbox",
      subscriptions: [{ provider: "gitlab", target: { gitlab: { projectID: 7 } }, ref: null }],
    });
    expect(await store.deleteExpiredStartTokens(new Date(NOW.getTime() + 8 * 24 * 60 * 60 * 1000))).toBe(1);
    expect(await store.startToken(INSTALL_ID, NOW)).toBeNull();
  });
});

describe("HTTP /v1/subscriptions", () => {
  function app(): ReturnType<typeof createApp> {
    return createApp({
      store,
      apns: null,
      now: () => NOW,
      hookSecret: HOOK_SECRET,
      publicBaseURL: "https://relay.example.com",
      log: () => {},
    });
  }
  const auth = { "X-Install-Id": INSTALL_ID, Authorization: "Bearer secret", "Content-Type": "application/json" };

  it("requires auth", async () => {
    const res = await app().request("/v1/subscriptions", {
      method: "POST",
      body: JSON.stringify({ subscriptions: [] }),
    });
    expect(res.status).toBe(401);
  });

  it("replaces and deletes the live-events list", async () => {
    const appInstance = app();
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    const post = await appInstance.request("/v1/subscriptions", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({
        subscriptions: [
          {
            provider: "gitlab",
            target: { gitlab: { projectID: 7 } },
            ref: "main",
            kinds: ["pipeline", "job"],
          },
          { provider: "github", target: { github: { owner: "acme", repo: "web" } }, kinds: null },
        ],
      }),
    });
    expect(post.status).toBe(204);
    expect(await store.eventSubscriptions(INSTALL_ID, NOW)).toEqual([
      { provider: "gitlab", target: { gitlab: { projectID: 7 } }, ref: "main", kinds: ["pipeline", "job"] },
      { provider: "github", target: { github: { owner: "acme", repo: "web" } }, ref: null, kinds: null },
    ]);

    const del = await appInstance.request("/v1/subscriptions", {
      method: "DELETE",
      headers: { "X-Install-Id": INSTALL_ID, Authorization: "Bearer secret" },
    });
    expect(del.status).toBe(204);
    expect(await store.eventSubscriptions(INSTALL_ID, NOW)).toEqual([]);
  });

  it("rejects invalid bodies with the reason", async () => {
    const appInstance = app();
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    for (const body of [
      { subscriptions: "nope" },
      { subscriptions: [{}] },
      { subscriptions: [{ provider: "sourcehut", target: { gitlab: { projectID: 1 } } }] },
      { subscriptions: [{ provider: "gitlab", target: {} }] },
      { subscriptions: [{ provider: "gitlab", target: { gitlab: { projectID: 1 }, github: { owner: "a", repo: "b" } } }] },
      { subscriptions: [{ provider: "gitlab", target: { gitlab: { pipelineID: 1 } } }] },
      { subscriptions: [{ provider: "gitlab", target: { gitlab: { projectID: 1 } }, ref: 5 }] },
      { subscriptions: [{ provider: "gitlab", target: { gitlab: { projectID: 1 } }, kinds: ["nope"] }] },
    ]) {
      const res = await appInstance.request("/v1/subscriptions", {
        method: "POST",
        headers: auth,
        body: JSON.stringify(body),
      });
      expect(res.status).toBe(400);
    }
    // a Git secret a stale client might still send is not stored
    const res = await appInstance.request("/v1/subscriptions", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({
        subscriptions: [{ provider: "gitlab", target: { gitlab: { projectID: 1 } }, accessToken: "glpat-x" }],
      }),
    });
    expect(res.status).toBe(204);
    expect(JSON.stringify(await store.eventSubscriptions(INSTALL_ID, NOW))).not.toContain("glpat-x");
  });

  it("valid kinds pass validation", async () => {
    const appInstance = app();
    await store.ensureInstall(INSTALL_ID, sha256("secret"));
    for (const kind of [
      "merge_request",
      "issue",
      "note",
      "push",
      "release",
      "deployment",
      "check_run",
    ]) {
      const res = await appInstance.request("/v1/subscriptions", {
        method: "POST",
        headers: auth,
        body: JSON.stringify({
          subscriptions: [{ provider: "gitlab", target: { gitlab: { projectID: 1 } }, kinds: [kind] }],
        }),
      });
      expect(res.status).toBe(204);
    }
  });
});
