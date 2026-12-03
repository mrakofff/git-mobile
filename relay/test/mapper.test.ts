import { describe, expect, it } from "vitest";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import {
  contentState,
  stageSummary,
  activityStatus,
  gitHubCiStatus,
  parseTimestamp,
  type StageInput,
} from "../src/mapper.js";

const FIXTURES = join(import.meta.dirname, "..", "fixtures", "content-state");

const NOW = new Date("2026-06-01T12:00:00.000Z");
const START = new Date("2026-06-01T11:30:00.000Z");

describe("mapper golden fixtures", () => {
  const files = readdirSync(FIXTURES).filter((f) => f.endsWith(".json"));
  it("has fixtures", () => expect(files.length).toBeGreaterThanOrEqual(6));
});

// The generator (test/generate-fixtures.ts) holds the inputs; these
// tests regenerate each fixture in-memory and assert byte equality
// with the committed files.
describe("mapper regenerates fixtures byte-for-byte", () => {
  const cases = fixtureCases();
  for (const c of cases) {
    it(c.file, () => {
      const state = contentState(
        {
          status: c.status,
          startedAt: START,
          createdAt: START,
          duration: c.duration,
        },
        c.stages,
        NOW
      );
      const committed = readFileSync(
        join(FIXTURES, c.file),
        "utf8"
      ).replace(/\n$/, "");
      expect(JSON.stringify(state, null, 2)).toBe(committed);
    });
  }
});

function stage(
  name: string,
  rows: Array<[StageInput["rows"][number]["attempt"], string]>
): StageInput {
  return {
    id: name.toLowerCase(),
    name,
    rows: rows.map(([attempt, status]) => ({ attempt, status })),
  };
}

function fixtureCases(): Array<{
  file: string;
  status: string;
  stages: StageInput[];
  duration: number | null;
}> {
  return [
    { file: "waiting-no-stages.json", status: "created", stages: [], duration: null },
    {
      file: "running-first-stage.json",
      status: "running",
      stages: [stage("build", [["only", "running"]]), stage("test", [["only", "created"]])],
      duration: null,
    },
    {
      file: "running-progress.json",
      status: "running",
      stages: [
        stage("build", [["only", "success"]]),
        stage("test", [
          ["only", "success"],
          ["latest", "running"],
          ["earlier", "failed"],
        ]),
        stage("deploy", [["only", "created"]]),
      ],
      duration: null,
    },
    {
      file: "waiting-resource.json",
      status: "running",
      stages: [stage("build", [["only", "waiting_for_resource"]])],
      duration: null,
    },
    {
      file: "failed-with-rerun.json",
      status: "failed",
      stages: [
        stage("build", [["only", "success"]]),
        stage("test", [
          ["latest", "failed"],
          ["earlier", "success"],
        ]),
      ],
      duration: 372.5,
    },
    {
      file: "passed-all-stages.json",
      status: "success",
      stages: [
        stage("build", [["only", "success"]]),
        stage("test", [["only", "success"], ["only", "skipped"]]),
        stage("deploy", [["only", "success"]]),
      ],
      duration: 1250,
    },
    {
      file: "canceled.json",
      status: "canceled",
      stages: [stage("build", [["only", "success"]]), stage("test", [["only", "canceled"]])],
      duration: 88,
    },
    {
      file: "manual-gate.json",
      status: "manual",
      stages: [stage("build", [["only", "success"]]), stage("deploy", [["only", "manual"]])],
      duration: 45.25,
    },
    { file: "skipped.json", status: "skipped", stages: [stage("build", [["only", "skipped"]])], duration: 0 },
    {
      file: "more-than-8-stages.json",
      status: "running",
      stages: Array.from({ length: 10 }, (_, i) =>
        stage(`stage${i + 1}`, [["only", i < 3 ? "success" : i === 3 ? "running" : "created"]])
      ),
      duration: null,
    },
    {
      file: "canceling.json",
      status: "canceling",
      stages: [stage("build", [["only", "success"]]), stage("test", [["only", "canceling"]])],
      duration: null,
    },
  ];
}

describe("unit mapping", () => {
  it("reduces raw statuses", () => {
    expect(activityStatus({ rawValue: "waiting_for_resource" })).toBe("waiting");
    expect(activityStatus({ rawValue: "success" })).toBe("passed");
    expect(activityStatus({ rawValue: "weird_new_status" })).toBe("unknown");
  });

  it("failed stage wins over running", () => {
    const s = stageSummary({
      id: "test",
      name: "test",
      rows: [
        { attempt: "only", status: "success" },
        { attempt: "only", status: "running" },
        { attempt: "only", status: "failed" },
      ],
    });
    expect(s.status).toBe("failed");
    // Both success and failed rows are terminal (isTerminal), so done = 2.
    expect(s.done).toBe(2);
    expect(s.total).toBe(3);
  });

  it("manual jobs are not counted as pending work", () => {
    const state = contentState(
      { status: "running", startedAt: START, createdAt: START, duration: null },
      [stage("build", [["only", "success"]]), stage("deploy", [["only", "manual"]])],
      NOW
    );
    expect(state.totalJobs).toBe(1);
    expect(state.stages[1]?.status).toBe(5);
  });

  it("parses ISO and GitLab's legacy UTC timestamps", () => {
    expect(parseTimestamp("2026-06-01T11:30:00.000Z")?.toISOString()).toBe(
      "2026-06-01T11:30:00.000Z"
    );
    expect(parseTimestamp("2026-06-01 11:30:00 UTC")?.toISOString()).toBe(
      "2026-06-01T11:30:00.000Z"
    );
    expect(parseTimestamp("2026-06-01 13:30:00 +0200")?.toISOString()).toBe(
      "2026-06-01T11:30:00.000Z"
    );
    expect(parseTimestamp("nope")).toBeNull();
    expect(parseTimestamp(null)).toBeNull();
  });

  it("GitHub mapping matches the Swift adapter", () => {
    expect(gitHubCiStatus("completed", "success")).toBe("success");
    expect(gitHubCiStatus("completed", "action_required")).toBe("manual");
    expect(gitHubCiStatus("waiting", null)).toBe("waiting_for_resource");
    expect(gitHubCiStatus("", "failure")).toBe("failed");
  });
});
