# Relay ↔ app contract (v2)

The relay exists so Live Activities (and later push alerts) keep updating
after iOS suspends the app. **The relay never receives or stores a Git
host token or any other Git secret.** The app creates a webhook on the Git
host with its own token (on the device); the host posts pipeline events to
the relay, which turns them into `content-state` and sends APNs. All JSON,
UTF-8, `Content-Type: application/json`.

## Auth

Every `/v1/live-activities` request carries `X-Install-Id: <uuid>` and
`Authorization: Bearer <installSecret>`. The app generates both once per
install (secret = 32 random bytes, base64url) and keeps them in the
Keychain. The relay stores only `sha256(secret)` per install id and creates
the install row on first sight (trust on first use). Requests with a wrong
secret get 401.

## POST /v1/live-activities

Registers (or refreshes) one tracked pipeline. Idempotent per
`(installId, activityId)`; the app calls it again whenever the activity push
token changes (a refresh keeps the accumulated job state and the TTL anchor).

```json
{
  "activityId": "ActivityKit activity id",
  "pushToken": "hex push token of the Live Activity",
  "environment": "sandbox | production",
  "provider": "gitlab | github | bitbucket",
  "target": {
    "gitlab": { "projectID": 123, "pipelineID": 456 },
    "github": { "owner": "o", "repo": "r", "runID": 789 },
    "bitbucket": { "workspace": "w", "repoSlug": "r", "pipelineUUID": "…" }
  },
  "attributes": {
    "projectPath": "group/project",
    "ref": "main",
    "pipelineNumber": 123,
    "webURL": "https://…"
  }
}
```

Exactly one of `target.gitlab` / `target.github` / `target.bitbucket`,
matching `provider`. `target` is only the identifiers needed to match an
incoming webhook to this activity (not a secret). `attributes` mirrors
`PipelineActivityAttributes` (static part of the activity). Unknown fields
(for example credentials a stale client might still send) are ignored and
never stored.

Response, always `200`:

```json
{ "hookURL": "https://relay.example.com/v1/hooks/<installId>/<hookToken>" }
```

Validation errors `400`, auth `401`. The `bitbucket` provider is accepted
and stored, but no webhook is handled for it yet.

### hookToken

Issued by the relay, **not** a Git secret:
`hookToken = base64url(HMAC-SHA256(HOOK_SECRET, "hook:" + installId))`.
It is deterministic per install, so the relay stores nothing for it and the
same URL is returned on every register. The app configures it on the Git
host as the webhook secret (GitLab: "Secret token", GitHub: "Secret") and
uses the whole `hookURL` as the webhook URL.

## POST /v1/hooks/:installId/:hookToken

Called by the Git host, no `Authorization` header. A delivery is accepted
only if **both** hold:

1. the path `:hookToken` equals `hookToken(installId)` (constant-time);
2. the provider's own check passes (below).

Anything else — bad token or signature, tampered or malformed body, unknown
install, unknown event, no matching activity, body over 2 MB — answers
`204` with no side effects, exactly like a success, so the endpoint is not
an oracle for registrations.

| Provider | Selected by header | Authenticity |
|---|---|---|
| GitLab | `X-Gitlab-Event: Pipeline Hook` | `X-Gitlab-Token` equals `hookToken` |
| GitHub | `X-GitHub-Event: workflow_run` or `workflow_job` (`ping` is ignored) | `X-Hub-Signature-256: sha256=<hex HMAC-SHA256(hookToken, raw body)>` |
| Bitbucket | — | not handled |

### GitLab Pipeline Hook

The payload carries the whole pipeline, so one event is the full state.
Used fields: `object_kind` (must be `pipeline` when present),
`project.id`, `object_attributes.{id, status, stages, created_at,
duration}`, `builds[]` and `bridges[]` (trigger jobs, each with
`id, stage, name, status, started_at`). Timestamps are ISO-8601 or the
legacy `YYYY-MM-DD HH:MM:SS UTC`.

- Matching: `provider = gitlab`, `target.gitlab.projectID == project.id`,
  `target.gitlab.pipelineID == object_attributes.id`.
- Stages are built from the jobs only (like the app's stage projector),
  ordered by `object_attributes.stages`, then lowest job id. Within a stage a
  repeated `(job|bridge, name)` is a re-run: the highest id is the latest
  attempt, earlier ones do not count. (Assumption: the payload normally lists
  only the latest attempts; both forms reduce identically.)
- `startedAt` = earliest `builds[].started_at` (the API's pipeline
  `started_at` is the first job start; the payload has no such field), else
  `created_at`. `duration` = `object_attributes.duration`.
- The activity ends (`end` push, row deleted) when `status` is not one of
  `created waiting_for_resource preparing waiting_for_callback pending
  running canceling scheduled`.

### GitHub workflow_run + workflow_job

`workflow_run` has the run status/conclusion but no jobs; `workflow_job` has
one job but no run status. The relay merges them per tracked run, on the
activity row (public metadata only; deleted with the row, so at the final
`end` or after the TTL).

- Matching: `provider = github`, `repository.full_name` equals
  `target.github.owner/repo` (case-insensitive) and `workflow_run.id` /
  `workflow_job.run_id` equals `target.github.runID`. Events for runs nobody
  tracks store nothing.
- `workflow_run`: `status, conclusion, run_attempt, created_at,
  run_started_at, updated_at` replace the run info.
- `workflow_job`: `id, run_attempt, name, status, conclusion, created_at,
  started_at` upsert one job (max 500 per run). A status never moves
  backwards (`queued` < `in_progress` < `completed`), so out-of-order
  deliveries are harmless. Only the highest `run_attempt` counts.
- Reduction, like the app's GitHub adapter: one synthetic stage `Jobs`
  (none while no job is known), status/conclusion mapped to the CI
  vocabulary (`completed`+`success` → `success`, `failure|timed_out|
  startup_failure` → `failed`, `cancelled|stale` → `canceled`,
  `skipped|neutral` → `skipped`, `action_required` → `manual`,
  `in_progress` → `running`, `queued|pending` → `pending`, `requested` →
  `created`, `waiting` → `waiting_for_resource`), run start =
  `run_started_at ?? created_at`, `duration = updated_at − start` once
  finished.
- The activity ends when the run's mapped status is no longer active, i.e.
  on `workflow_run` `completed`. Job events alone never end it.
- Limits (assumptions): jobs that finished before the webhook existed are
  unknown to the relay until they emit another event, so totals can
  undercount for a run that was already in progress when tracking began.
  Before the first `workflow_run` event the run counts as `running`, with the
  start taken from the earliest job timestamp.

### Pushes

A push is sent for the first state and whenever the content state differs
from the last one pushed (`update`, priority 10 when status/stage/stages
changed, else 5); the final state is sent as `end`. APNs `410` /
`BadDeviceToken` drops the row.

## What the relay stores

`installs`: install id + `sha256(installSecret)`. `live_activities`: install
id, activity id, push token, environment, provider, `target` ids,
`attributes`, creation time (TTL anchor), the last pushed content state and,
for GitHub, the run info + job states. No Git token, no API host URL, no
webhook secret (derived on demand from `HOOK_SECRET`). A row is deleted
after the final `end`, on APNs `410`/`BadDeviceToken`, on `DELETE`, or 24 h
after first registration (hourly sweep; expired rows are also ignored by the
hook handler).

## DELETE /v1/live-activities/:activityId

Stops tracking and erases the stored token. Response `204` (also if unknown).

## GET /healthz

`200 {"ok":true}`, no auth.

## APNs payload (Live Activity)

Headers: `apns-push-type: liveactivity`, topic
`com.low-skilled-developers.git-mobile.push-type.liveactivity`,
`apns-priority` 10 for the final push and status changes, 5 for progress-only
changes. Body:

```json
{
  "aps": {
    "timestamp": 1760000000,
    "event": "update | end",
    "content-state": { "…ContentState…" },
    "stale-date": 1760000120,
    "dismissal-date": 1760000900
  }
}
```

`stale-date` = now + 120 s on updates; `dismissal-date` only on `end`
(now + 15 min).

## content-state JSON

Must decode with ActivityKit's default `JSONDecoder` into
`PipelineActivityAttributes.ContentState` (`Shared/PipelineActivityAttributes.swift`):

| field | JSON |
|---|---|
| `status` | string: `waiting running canceling passed failed canceled skipped manual unknown` |
| `stage` | string, optional (omit when none) |
| `stages` | array of `{name:string(≤10 chars), status:0…6, done:0…255, total:0…255}`; stage status numbers: pending 0, running 1, passed 2, failed 3, canceled 4, manual 5, skipped 6 |
| `hiddenStages`, `stagesDone`, `stagesTotal`, `completedJobs`, `totalJobs` | integers |
| `startedAt` | number: seconds since 2001-01-01 UTC (Swift default `Date` coding), optional |
| `duration` | number of seconds, optional |

`stages` holds at most 8 entries; the rest is counted in `hiddenStages`. The
whole payload stays under 4 KB. The status/stage reduction must match
`GitMobile/Features/Pipelines/PipelineActivityStateMapper.swift` exactly;
`relay/fixtures/content-state/*.json` are the shared golden files — the relay
tests assert its mapper output equals them, and
`GitMobileTests` decodes the same files with `ContentState`.
`relay/fixtures/webhooks/` holds the provider payloads: `gitlab/<name>.json`
reduces to `content-state/<name>.json`; `github/<scenario>/NN-<event>-<action>.json`
are replayed in order (`jobs-in-parts` → `github-jobs-partial.json` after step 6,
`github-passed.json` after step 9; `failed` → `github-failed.json`).

## Webhook setup the app performs (for reference)

- GitLab: `POST /projects/:id/hooks` with `url = hookURL`, `token = hookToken`,
  `pipeline_events = true`, every other event off (`push_events = false`),
  `enable_ssl_verification = true`. Needs Maintainer/Owner on the project.
- GitHub: `POST /repos/:owner/:repo/hooks` with `name = web`,
  `events = [workflow_run, workflow_job]`, `config = {url = hookURL,
  content_type = json, secret = hookToken, insecure_ssl = 0}`. Needs admin
  access to the repository.
- The hook is removed (`DELETE …/hooks/:id`) when the project has no tracked
  pipelines left; only hooks whose URL equals the relay `hookURL` are touched.
