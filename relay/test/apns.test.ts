import { describe, expect, it } from "vitest";
import { buildPayload, encodeContentState, ApnsClient, type ApnsHttp } from "../src/apns.js";
import type { ContentState } from "../src/mapper.js";

const NOW = new Date("2026-06-01T12:00:00.000Z");

const state: ContentState = {
  status: "running",
  stage: "test",
  stages: [
    { name: "build", status: "passed" as const, done: 1, total: 1 },
    { name: "test", status: "running" as const, done: 1, total: 2 },
  ],
  hiddenStages: 0,
  stagesDone: 1,
  stagesTotal: 2,
  completedJobs: 2,
  totalJobs: 3,
  startedAt: 802006200,
};

describe("APNs payload", () => {
  it("update payload matches the contract", () => {
    // 2026-06-01T12:00:00Z = 1_780_315_200; +120 s stale-date.
    const payload = buildPayload({
      environment: "production",
      pushToken: "abc",
      activityId: "a1",
      event: "update",
      contentState: state,
      priority: 10,
      now: NOW,
    });
    expect(payload).toEqual({
      aps: {
        timestamp: 1_780_315_200,
        event: "update",
        "content-state": encodeContentState(state),
        "stale-date": 1_780_315_320,
      },
    });
    expect(JSON.stringify(payload).length).toBeLessThan(4096);
  });

  it("end payload adds dismissal-date", () => {
    const payload = buildPayload({
      environment: "production",
      pushToken: "abc",
      activityId: "a1",
      event: "end",
      contentState: state,
      priority: 10,
      now: NOW,
    }) as { aps: Record<string, unknown> };
    expect(payload.aps["dismissal-date"]).toBe(1_780_315_200 + 900);
  });

  it("omits null fields (ActivityKit decoding)", () => {
    const encoded = encodeContentState({ ...state, stage: null, startedAt: undefined, duration: 12 });
    expect(encoded).not.toHaveProperty("stage");
    expect(encoded).not.toHaveProperty("startedAt");
    expect(encoded.duration).toBe(12);
  });
});

describe("ApnsClient against a mock transport", () => {
  function mockHTTP(status: number, responseBody: unknown = { reason: "BadReason" }): {
    http: ApnsHttp;
    calls: Array<{ path: string; headers: Record<string, string>; body: unknown; host: string }>;
  } {
    const calls: Array<{ path: string; headers: Record<string, string>; body: unknown; host: string }> = [];
    const http: ApnsHttp = {
      async request(addr, method, path, headers, body) {
        calls.push({ path, headers, body, host: addr.host });
        void method;
        return { status, json: responseBody };
      },
    };
    return { http, calls };
  }

  const config = { keyP8: "unused-in-tests", keyId: "KID", teamId: "TEAM" };
  /** Tests never sign a real JWT. */
  const fakeSign = async () => "fake.jwt.token";

  it("sandbox endpoint, topic, push type and priority", async () => {
    const { http, calls } = mockHTTP(200);
    const client = new ApnsClient(config, http, fakeSign);
    const res = await client.send({
      environment: "sandbox",
      pushToken: "f".repeat(64),
      activityId: "a1",
      event: "update",
      contentState: state,
      priority: 5,
      now: NOW,
    });
    expect(res.ok).toBe(true);
    expect(calls[0]?.host).toBe("api.sandbox.push.apple.com");
    expect(calls[0]?.path).toBe("/3/device/" + "f".repeat(64));
    expect(calls[0]?.headers["apns-topic"]).toBe(
      "com.low-skilled-developers.git-mobile.push-type.liveactivity"
    );
    expect(calls[0]?.headers["apns-push-type"]).toBe("liveactivity");
    expect(calls[0]?.headers["apns-priority"]).toBe("5");
  });

  it("production endpoint for production rows", async () => {
    const { http, calls } = mockHTTP(200);
    const client = new ApnsClient(config, http, fakeSign);
    await client.send({
      environment: "production",
      pushToken: "f".repeat(64),
      activityId: "a1",
      event: "end",
      contentState: state,
      priority: 10,
      now: NOW,
    });
    expect(calls[0]?.host).toBe("api.push.apple.com");
  });

  it("flags 410 and BadDeviceToken as unregistered", async () => {
    for (const [status, reason] of [
      [410, "Unregistered"],
      [400, "BadDeviceToken"],
    ] as const) {
      const { http } = mockHTTP(status, { reason });
      const client = new ApnsClient(config, http, fakeSign);
      const res = await client.send({
        environment: "production",
        pushToken: "f".repeat(64),
        activityId: "a1",
        event: "update",
        contentState: state,
        priority: 5,
        now: NOW,
      });
      expect(res.unregistered, `${status} ${reason}`).toBe(true);
    }
  });
});
