import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import {
  EVENT_KINDS,
  clampBrief,
  gitlabPipelineEvent,
  githubJobEvent,
  githubRunEvent,
  type EventEnvelope,
} from "../src/events.js";
import { createFanout, subscribersFor, type LiveSubscription } from "../src/fanout.js";
import { parseWorkflowRun } from "../src/mapper.js";

const NOW = new Date("2026-06-01T12:00:00Z");
const FIXTURES = join(import.meta.dirname, "..", "fixtures");

const gitlabFixture = (name: string) =>
  readFileSync(join(FIXTURES, "webhooks", "gitlab", `${name}.json`), "utf8");

const githubFixture = (scenario: string, file: string) =>
  readFileSync(join(FIXTURES, "webhooks", "github", scenario, file), "utf8");

describe("EVENT_KINDS", () => {
  it("is the ticket's nine kinds", () => {
    expect(EVENT_KINDS).toEqual([
      "pipeline",
      "job",
      "merge_request",
      "issue",
      "note",
      "push",
      "release",
      "deployment",
      "check_run",
    ]);
  });
});

describe("clampBrief", () => {
  it("caps each field and stays under 256 serialized characters", () => {
    const brief = clampBrief({
      title: "x".repeat(400),
      actor: "a".repeat(200),
      status: "s".repeat(100),
      url: "https://example.com/" + "u".repeat(400),
    });
    // Every field clamped, then the whole brief still overflows 256 so
    // the url (largest) is dropped and the rest fits.
    expect(brief).toEqual({
      title: "x".repeat(119) + "…",
      actor: "a".repeat(59) + "…",
      status: "s".repeat(29) + "…",
    });
    expect(JSON.stringify(brief).length).toBeLessThanOrEqual(256);
  });

  it("drops fields in size order when the whole brief still overflows", () => {
    const brief = clampBrief({
      title: "t".repeat(120),
      actor: "a".repeat(60),
      status: "s".repeat(30),
      url: "u".repeat(90),
    });
    // 120 + 60 + 30 + 90 plus keys/quotes exceeds 256: url goes first,
    // then actor, until it fits.
    expect(brief.url).toBeUndefined();
    expect(JSON.stringify(brief).length).toBeLessThanOrEqual(256);
    expect(brief.title).toBeDefined();
    expect(brief.status).toBeDefined();
  });

  it("keeps a short brief untouched and tolerates omissions", () => {
    expect(clampBrief({ title: "t", status: "passed" })).toEqual({
      title: "t",
      status: "passed",
    });
    expect(clampBrief({})).toEqual({});
  });
});

describe("gitlabPipelineEvent", () => {
  it("reduces the Pipeline Hook fixture to a pipeline envelope", () => {
    const event = gitlabPipelineEvent(JSON.parse(gitlabFixture("running-progress")), NOW);
    expect(event).toEqual({
      kind: "pipeline",
      provider: "gitlab",
      project: "gitlab:7",
      entity: { id: 31, ref: "main" },
      action: "running",
      occurredAt: "2026-06-01T11:30:00.000Z",
      brief: {
        status: "running",
        actor: "Ada",
        url: "https://gitlab.example.com/acme/web/-/pipelines/31",
      },
    } satisfies EventEnvelope);
    expect(JSON.stringify(event?.brief).length).toBeLessThanOrEqual(256);
  });

  it("nulls on unusable payloads (wrong kind, no ids, no status)", () => {
    expect(gitlabPipelineEvent(null, NOW)).toBeNull();
    expect(gitlabPipelineEvent({}, NOW)).toBeNull();
    expect(gitlabPipelineEvent({ object_kind: "push" }, NOW)).toBeNull();
    expect(gitlabPipelineEvent({ object_kind: "pipeline", project: { id: 7 } }, NOW)).toBeNull();
    expect(
      gitlabPipelineEvent(
        { object_kind: "pipeline", project: { id: 7 }, object_attributes: { id: 31 } },
        NOW
      )
    ).toBeNull();
  });

  it("falls back through updated_at → created_at → now and name → username", () => {
    const noUser = gitlabPipelineEvent(
      {
        object_kind: "pipeline",
        project: { id: 7 },
        object_attributes: { id: 1, status: "SUCCESS", ref: "main" },
      },
      NOW
    );
    expect(noUser).toMatchObject({
      occurredAt: NOW.toISOString(),
      action: "success",
      brief: { status: "success" },
    });
  });
});

describe("githubRunEvent", () => {
  it("reduces the workflow_run fixture to a pipeline envelope", () => {
    const event = githubRunEvent(
      JSON.parse(githubFixture("jobs-in-parts", "01-workflow_run-in_progress.json")),
      NOW
    );
    expect(event).toEqual({
      kind: "pipeline",
      provider: "github",
      project: "github:acme/web",
      entity: { id: 9001, ref: "main" },
      action: "in_progress",
      occurredAt: "2026-06-01T11:30:05.000Z",
      brief: { actor: "ada", status: "in_progress" },
    } satisfies EventEnvelope);
    expect(JSON.stringify(event?.brief).length).toBeLessThanOrEqual(256);
  });

  it("uses the conclusion once the run completed", () => {
    const event = githubRunEvent(
      JSON.parse(githubFixture("jobs-in-parts", "09-workflow_run-completed.json")),
      NOW
    );
    expect((event?.brief as { status?: string }).status).toBe("success");
    expect(event?.action).toBe("completed");
  });

  it("nulls on unusable payloads", () => {
    expect(githubRunEvent(null, NOW)).toBeNull();
    expect(githubRunEvent({ workflow_run: { id: 1 } }, NOW)).toBeNull();
    expect(githubRunEvent(parseWorkflowRun({}), NOW)).toBeNull();
    expect(githubRunEvent({ repository: { full_name: "acme/web" } }, NOW)).toBeNull();
  });
});

describe("githubJobEvent", () => {
  it("reduces the workflow_job fixture to a job envelope", () => {
    const event = githubJobEvent(
      JSON.parse(githubFixture("jobs-in-parts", "04-workflow_job-completed.json")),
      NOW
    );
    expect(event).toEqual({
      kind: "job",
      provider: "github",
      project: "github:acme/web",
      entity: { id: 1, iid: 9001 },
      action: "completed",
      occurredAt: "2026-06-01T11:30:10.000Z",
      brief: { title: "build", actor: "ada", status: "success" },
    } satisfies EventEnvelope);
    expect(JSON.stringify(event?.brief).length).toBeLessThanOrEqual(256);
  });

  it("nulls on unusable payloads", () => {
    expect(githubJobEvent(null, NOW)).toBeNull();
    expect(githubJobEvent({ workflow_job: {} }, NOW)).toBeNull();
    expect(githubJobEvent({ repository: { full_name: "acme/web" } }, NOW)).toBeNull();
  });
});

const gitlabProject: LiveSubscription = {
  provider: "gitlab",
  target: { gitlab: { projectID: 7 } },
  ref: null,
  kinds: null,
};

describe("subscribersFor", () => {
  it("matches by provider, project key, ref and kinds", () => {
    const event: EventEnvelope = {
      kind: "pipeline",
      provider: "gitlab",
      project: "gitlab:7",
      entity: { id: 31, ref: "main" },
      action: "running",
      occurredAt: NOW.toISOString(),
      brief: { status: "running" },
    };
    const otherProvider: LiveSubscription = { ...gitlabProject, provider: "github" };
    const otherProject: LiveSubscription = {
      ...gitlabProject,
      target: { gitlab: { projectID: 8 } },
    };
    const otherRef: LiveSubscription = { ...gitlabProject, ref: "release" };
    const otherKind: LiveSubscription = { ...gitlabProject, kinds: ["issue"] };
    const pipelineKind: LiveSubscription = { ...gitlabProject, kinds: ["pipeline", "job"] };
    expect(
      subscribersFor(
        [otherProvider, otherProject, otherRef, otherKind, pipelineKind, gitlabProject],
        event
      )
    ).toEqual([pipelineKind, gitlabProject]);
  });

  it("an envelope without a ref matches every ref filter of its project", () => {
    const event: EventEnvelope = {
      kind: "job",
      provider: "github",
      project: "github:acme/web",
      entity: { id: 1 },
      action: "queued",
      occurredAt: NOW.toISOString(),
      brief: {},
    };
    const subs: LiveSubscription[] = [
      { provider: "github", target: { github: { owner: "Acme", repo: "web" } }, ref: "main", kinds: null },
      { provider: "github", target: { github: { owner: "acme", repo: "web" } }, ref: null, kinds: [] },
    ];
    // Only the ref-less subscription matches (job entity carries no ref).
    expect(subscribersFor(subs, event)).toEqual([subs[1]]);
  });
});

describe("createFanout", () => {
  it("delivers dispatches to every subscriber with the stamped id", () => {
    const fanout = createFanout();
    const got: Array<{ installId: string; id: number }> = [];
    const stop = fanout.subscribe((installId, event) => got.push({ installId, id: event.id }));
    fanout.dispatch("install-1", { ...gitlabPipelineEvent(
      JSON.parse(gitlabFixture("running-progress")), NOW
    )!, id: 4 });
    fanout.dispatch("install-2", { ...githubRunEvent(
      JSON.parse(githubFixture("jobs-in-parts", "01-workflow_run-in_progress.json")), NOW
    )!, id: 5 });
    expect(got).toEqual([
      { installId: "install-1", id: 4 },
      { installId: "install-2", id: 5 },
    ]);

    stop();
    fanout.dispatch("install-1", { ...gitlabPipelineEvent(
      JSON.parse(gitlabFixture("running-progress")), NOW
    )!, id: 6 });
    expect(got).toHaveLength(2); // unsubscribe works
  });

  it("a broken consumer does not stop the others", () => {
    const fanout = createFanout();
    const got: string[] = [];
    fanout.subscribe(() => {
      throw new Error("boom");
    });
    fanout.subscribe((_install, event) => got.push(event.kind));
    fanout.dispatch("install-1", { ...gitlabPipelineEvent(
      JSON.parse(gitlabFixture("running-progress")), NOW
    )!, id: 1 });
    expect(got).toEqual(["pipeline"]);
  });
});
