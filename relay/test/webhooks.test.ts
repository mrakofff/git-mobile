import { describe, expect, it } from "vitest";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import {
  applyWorkflowJob,
  applyWorkflowRun,
  emptyHookState,
  githubRunState,
  gitlabPipelineHook,
  parseWorkflowJob,
  parseWorkflowRun,
  type HookState,
} from "../src/mapper.js";

const FIXTURES = join(import.meta.dirname, "..", "fixtures");
const NOW = new Date("2026-06-01T12:00:00.000Z");

function golden(name: string): string {
  return readFileSync(join(FIXTURES, "content-state", `${name}.json`), "utf8").replace(
    /\n$/,
    ""
  );
}

function payload(path: string): unknown {
  return JSON.parse(readFileSync(join(FIXTURES, "webhooks", path), "utf8"));
}

describe("GitLab Pipeline Hook payloads reduce to the golden content states", () => {
  const files = readdirSync(join(FIXTURES, "webhooks", "gitlab")).filter((f) =>
    f.endsWith(".json")
  );
  it("covers every scenario", () => expect(files.length).toBe(11));
  for (const file of files) {
    it(file, () => {
      const hook = gitlabPipelineHook(payload(`gitlab/${file}`), NOW);
      expect(hook).not.toBeNull();
      expect(JSON.stringify(hook?.state, null, 2)).toBe(golden(file.replace(".json", "")));
      expect(hook?.projectID).toBe(7);
      expect(hook?.pipelineID).toBe(31);
    });
  }

  it("ends the activity exactly for non-active pipeline statuses", () => {
    const terminal = (f: string) =>
      gitlabPipelineHook(payload(`gitlab/${f}.json`), NOW)?.terminal;
    expect(terminal("running-progress")).toBe(false);
    expect(terminal("canceling")).toBe(false);
    expect(terminal("waiting-no-stages")).toBe(false);
    expect(terminal("passed-all-stages")).toBe(true);
    expect(terminal("failed-with-rerun")).toBe(true);
    expect(terminal("canceled")).toBe(true);
    expect(terminal("manual-gate")).toBe(true);
  });

  it("orders stages by object_attributes.stages, not payload order", () => {
    const p = payload("gitlab/running-progress.json") as {
      builds: unknown[];
    };
    p.builds.reverse();
    const hook = gitlabPipelineHook(p, NOW);
    expect(hook?.state.stages.map((s) => s.name)).toEqual(["build", "test", "deploy"]);
  });

  it("counts bridges as trigger-job rows", () => {
    const p = payload("gitlab/running-first-stage.json") as Record<string, unknown>;
    p.bridges = [
      { id: 5000, stage: "test", name: "downstream", status: "running", started_at: null },
    ];
    const hook = gitlabPipelineHook(p, NOW);
    expect(hook?.state.totalJobs).toBe(3);
    expect(hook?.state.stages[1]).toMatchObject({ name: "test", total: 2 });
  });

  it("rejects payloads that are not a usable pipeline event", () => {
    expect(gitlabPipelineHook(null, NOW)).toBeNull();
    expect(gitlabPipelineHook({ hello: "world" }, NOW)).toBeNull();
    expect(
      gitlabPipelineHook({ object_kind: "push", object_attributes: { id: 1, status: "x" }, project: { id: 1 } }, NOW)
    ).toBeNull();
    expect(
      gitlabPipelineHook({ object_attributes: { id: 1, status: "" }, project: { id: 1 } }, NOW)
    ).toBeNull();
    expect(gitlabPipelineHook({ object_attributes: { id: 1, status: "running" } }, NOW)).toBeNull();
  });
});

describe("GitHub workflow_run + workflow_job accumulate into the golden states", () => {
  const REGISTERED = new Date("2026-06-01T11:31:00Z");

  function replay(scenario: string, upTo?: number): HookState {
    const dir = join(FIXTURES, "webhooks", "github", scenario);
    const files = readdirSync(dir).filter((f) => f.endsWith(".json")).sort();
    let state = emptyHookState();
    for (const file of files.slice(0, upTo)) {
      const body = JSON.parse(readFileSync(join(dir, file), "utf8"));
      if (file.includes("-workflow_run-")) {
        const run = parseWorkflowRun(body);
        expect(run?.repo).toBe("acme/web");
        state = applyWorkflowRun(state, (run as NonNullable<typeof run>).run);
      } else {
        const job = parseWorkflowJob(body);
        expect(job?.runID).toBe(9001);
        state = applyWorkflowJob(state, (job as NonNullable<typeof job>).job);
      }
    }
    return state;
  }

  it("a run event alone has no jobs yet", () => {
    const result = githubRunState(replay("jobs-in-parts", 1), REGISTERED, NOW);
    expect(result?.terminal).toBe(false);
    expect(result?.state).toMatchObject({ status: "running", stages: [], totalJobs: 0 });
  });

  it("jobs arriving in parts: mid-run state", () => {
    const result = githubRunState(replay("jobs-in-parts", 6), REGISTERED, NOW);
    expect(result?.terminal).toBe(false);
    expect(JSON.stringify(result?.state, null, 2)).toBe(golden("github-jobs-partial"));
  });

  it("the run completing ends the activity with the final state", () => {
    const result = githubRunState(replay("jobs-in-parts"), REGISTERED, NOW);
    expect(result?.terminal).toBe(true);
    expect(JSON.stringify(result?.state, null, 2)).toBe(golden("github-passed"));
  });

  it("a failed job fails the run", () => {
    const result = githubRunState(replay("failed"), REGISTERED, NOW);
    expect(result?.terminal).toBe(true);
    expect(JSON.stringify(result?.state, null, 2)).toBe(golden("github-failed"));
  });

  it("job events before any run event count as running, starting at the first job", () => {
    const job = parseWorkflowJob(
      payload("github/jobs-in-parts/03-workflow_job-in_progress.json")
    );
    const state = applyWorkflowJob(emptyHookState(), (job as NonNullable<typeof job>).job);
    const result = githubRunState(state, REGISTERED, NOW);
    expect(result?.terminal).toBe(false);
    expect(result?.state.status).toBe("running");
    // earliest job start (11:30:10Z), not the registration time
    expect(result?.state.startedAt).toBe(802006210);
    expect(githubRunState(emptyHookState(), REGISTERED, NOW)).toBeNull();
  });

  it("an older event never moves a job or run backwards", () => {
    const full = replay("jobs-in-parts");
    const stale = parseWorkflowJob(
      payload("github/jobs-in-parts/03-workflow_job-in_progress.json")
    );
    const after = applyWorkflowJob(full, (stale as NonNullable<typeof stale>).job);
    expect(after).toBe(full);
    const staleRun = parseWorkflowRun(
      payload("github/jobs-in-parts/01-workflow_run-in_progress.json")
    );
    expect(applyWorkflowRun(full, (staleRun as NonNullable<typeof staleRun>).run)).toBe(full);
  });

  it("only the latest run attempt's jobs count", () => {
    let state = replay("failed", 3);
    const rerun = parseWorkflowJob({
      workflow_job: {
        id: 77,
        run_id: 9001,
        run_attempt: 2,
        name: "build",
        status: "in_progress",
        conclusion: null,
        created_at: "2026-06-01T11:50:00Z",
        started_at: "2026-06-01T11:50:05Z",
      },
      repository: { full_name: "acme/web" },
    });
    state = applyWorkflowJob(state, (rerun as NonNullable<typeof rerun>).job);
    const result = githubRunState(state, REGISTERED, NOW);
    expect(result?.state.totalJobs).toBe(1);
  });

  it("ignores payloads without the needed ids", () => {
    expect(parseWorkflowRun({ workflow_run: { id: 1 } })).toBeNull();
    expect(parseWorkflowJob({ workflow_job: { id: 1 }, repository: { full_name: "a/b" } })).toBeNull();
    expect(parseWorkflowRun(undefined)).toBeNull();
  });
});
