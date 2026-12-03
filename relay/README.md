# Git Mobile relay

Server-side companion for the Git Mobile Live Activities feature. The app
registers a tracked pipeline and creates a webhook on the Git host with its
own token; GitLab / GitHub post pipeline events to the relay, which builds
the `content-state` from the payload and pushes it to APNs so the activity
stays alive in the background.

**The relay never receives or stores Git host tokens** (nor does it call the
Git host at all). It keeps install ids, activity push tokens, provider +
target ids and GitHub job states — see CONTRACT.md, "What the relay stores".

## Run

```sh
npm ci
npm run dev        # tsx watch src/index.ts
npm test           # vitest run (fully mocked: no DB / APNs needed)
npm run build      # tsc --noEmit typecheck
```

Docker (Railway uses this via `railway.json`):

```sh
docker build -t git-mobile-relay .
docker run --rm -p 8080:8080 -e DATABASE_URL=postgres://... -e HOOK_SECRET=... \
  -e PUBLIC_BASE_URL=https://relay.example.com git-mobile-relay
```

## Environment

See `.env.example`.

| Variable | Required | Meaning |
| --- | --- | --- |
| `DATABASE_URL` | yes | PostgreSQL connection string (`PgStore` migrates on boot). |
| `HOOK_SECRET` | yes | At least 32 characters. Per-install webhook tokens are `HMAC-SHA256(HOOK_SECRET, "hook:" + installId)`, so nothing is stored for them. Rotating it invalidates every configured webhook. Not a Git credential. |
| `PUBLIC_BASE_URL` | yes in production | Public origin used to build the `hookURL` returned by register (default `http://localhost:${PORT}`). |
| `APNS_KEY_P8` | for pushes | Apple `.p8` key, base64-encoded. Without the full APNs triple the server runs with `apns = null` (no pushes). |
| `APNS_KEY_ID` | for pushes | Key ID from the Apple developer portal. |
| `APNS_TEAM_ID` | for pushes | Apple team ID. |
| `PORT` | no | Listen port (default `8080`). |

## HTTP API (see CONTRACT.md for the full schema)

- `GET /healthz` - liveness probe, no auth.
- `POST /v1/live-activities` - register one Live Activity.
  Auth: `X-Install-Id` + `Authorization: Bearer <installSecret>`
  (TOFU: the first secret seen is trusted; afterwards sha256 must match).
  Body: `activityId`, `pushToken`, `environment` (`sandbox`/`production`),
  `provider` (`gitlab`/`github`/`bitbucket`), exactly one
  `target.{gitlab|github|bitbucket}`, `attributes`. Always answers
  `200 {"hookURL": ...}`.
- `DELETE /v1/live-activities/:activityId` - always `204`; only removes
  the caller's own row.
- `POST /v1/hooks/:installId/:hookToken` - webhook receiver (GitLab
  "Pipeline Hook", GitHub `workflow_run` + `workflow_job`). The GitLab token
  header / GitHub HMAC signature are verified in constant time; anything
  unverifiable, malformed or unmatched still answers `204` without effects.

## Behaviour notes

- A push goes out when the content state changed; the final state is sent as
  `end` (with `dismissal-date = now + 15 min`) and the row is deleted. Rows
  are also deleted on APNs `410` / `400 BadDeviceToken`, on `DELETE`, and
  after the 24 h TTL (hourly sweep).
- GitHub sends run status and job status in separate events; the relay keeps
  the job states on the activity row until the row goes away.
- APNs: HTTP/2 + ES256 provider token (renewed every 45 min of
  validity), topic
  `com.low-skilled-developers.git-mobile.push-type.liveactivity`,
  priority 10 for status/final pushes and 5 for progress-only,
  `stale-date = now + 120 s`, sandbox host for `environment: sandbox`.
- `fixtures/content-state/` holds the golden content states (the
  `github-*.json` ones are hand-written, the rest come from
  `npx tsx test/generate-fixtures.ts`); `fixtures/webhooks/` holds provider
  payloads whose reduction must equal them. A GitMobileTests test decodes the
  same goldens with the Swift `ContentState`, so the two implementations stay
  in step.
- Bitbucket: registrations are accepted but no webhook is handled yet.
