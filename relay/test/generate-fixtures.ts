/**
 * Regenerates fixtures/content-state/*.json from test cases. Run with:
 *   npx tsx test/generate-fixtures.ts
 * The generated files are committed; tests assert the mapper's output
 * still equals them (and the Swift test decodes the same files).
 * `github-*.json` goldens are hand-written (they describe the webhook
 * replays in fixtures/webhooks/github) and not produced here.
 */
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { contentState, type StageInput } from "../src/mapper.js";

// A fixed "now": 2026-06-01T12:00:00Z.
const NOW = new Date("2026-06-01T12:00:00.000Z");
const START = new Date("2026-06-01T11:30:00.000Z");

function stage(
  name: string,
  rows: Array<[attempt: StageInput["rows"][number]["attempt"], status: string]>
): StageInput {
  return {
    id: name.toLowerCase(),
    name,
    rows: rows.map(([attempt, status]) => ({ attempt, status })),
  };
}

const cases: Array<{ file: string; status: string; stages: StageInput[]; duration: number | null }> = [
  {
    file: "waiting-no-stages.json",
    status: "created",
    stages: [],
    duration: null,
  },
  {
    file: "running-first-stage.json",
    status: "running",
    stages: [
      stage("build", [["only", "running"]]),
      stage("test", [["only", "created"]]),
    ],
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
    stages: [
      stage("build", [["only", "waiting_for_resource"]]),
    ],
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
    stages: [
      stage("build", [["only", "success"]]),
      stage("test", [["only", "canceled"]]),
    ],
    duration: 88,
  },
  {
    file: "manual-gate.json",
    status: "manual",
    stages: [
      stage("build", [["only", "success"]]),
      stage("deploy", [["only", "manual"]]),
    ],
    duration: 45.25,
  },
  {
    file: "skipped.json",
    status: "skipped",
    stages: [stage("build", [["only", "skipped"]])],
    duration: 0,
  },
  {
    file: "more-than-8-stages.json",
    status: "running",
    stages: Array.from({ length: 10 }, (_, i) =>
      stage(`stage${i + 1}`, [[i < 3 ? "only" : "only", i < 3 ? "success" : i === 3 ? "running" : "created"]])
    ),
    duration: null,
  },
  {
    file: "canceling.json",
    status: "canceling",
    stages: [
      stage("build", [["only", "success"]]),
      stage("test", [["only", "canceling"]]),
    ],
    duration: null,
  },
];

const outDir = join(import.meta.dirname, "..", "fixtures", "content-state");
mkdirSync(outDir, { recursive: true });
for (const c of cases) {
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
  writeFileSync(
    join(outDir, c.file),
    JSON.stringify(state, null, 2) + "\n"
  );
}
console.log(`Wrote ${cases.length} fixtures to ${outDir}`);
