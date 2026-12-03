import { describe, expect, it } from "vitest";
import { loadConfig } from "../src/config.js";

const BASE = { DATABASE_URL: "postgres://x", HOOK_SECRET: "s".repeat(32) };

describe("loadConfig", () => {
  it("requires HOOK_SECRET of a sane length", () => {
    expect(() => loadConfig({ DATABASE_URL: "postgres://x" })).toThrow(/HOOK_SECRET/);
    expect(() => loadConfig({ ...BASE, HOOK_SECRET: "short" })).toThrow(/at least/);
    expect(loadConfig(BASE).hookSecret).toBe("s".repeat(32));
  });

  it("runs without APNs when the key triple is incomplete", () => {
    expect(loadConfig(BASE).apns).toBeNull();
    expect(
      loadConfig({ ...BASE, APNS_KEY_P8: "QQ==", APNS_KEY_ID: "K", APNS_TEAM_ID: "T" }).apns
    ).toMatchObject({ keyId: "K", teamId: "T" });
  });
});
