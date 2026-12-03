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

Docker (the same `Dockerfile` Railway builds, see "Railway setup" below):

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

## Railway setup

Railway builds the service from this GitHub repository with `relay/Dockerfile`
(no registry image). Settings that live in code are in `relay/railway.json`.

1. **Postgres.** In the Railway project: `+ New` -> `Database` -> `PostgreSQL`
   (same project and environment as the service). `PgStore` creates its
   tables on first boot, nothing to run by hand.
2. **Service.** `+ New` -> `GitHub Repo` -> this repository. In the service
   Settings:
   - **Root Directory** = `relay` (so the Docker build context is `relay/`);
   - **Config file path** = `/relay/railway.json` (see the note below);
   - Builder is picked up from `railway.json` (`DOCKERFILE`). Leave Start
     Command empty: it comes from the image `CMD`.
3. **Generate Domain** (Settings -> Networking -> `Generate Domain`) **before**
   filling in variables: `PUBLIC_BASE_URL` needs the domain. Railway routes
   to the port the app listens on (`PORT` is injected by Railway, do not set
   it).
4. **Variables** (service -> Variables):

   | Variable | Value / where it comes from |
   | --- | --- |
   | `DATABASE_URL` | Reference `${{Postgres.DATABASE_URL}}` (use the actual name of the Postgres service). |
   | `HOOK_SECRET` | `openssl rand -base64 32` (>= 32 chars). Generate once and keep it. |
   | `PUBLIC_BASE_URL` | The generated domain with scheme and no trailing slash, e.g. `https://git-mobile-relay-production.up.railway.app`. |
   | `APNS_KEY_P8` | `base64 -i AuthKey_<id>.p8 \| tr -d '\n'` (one line, the `.p8` from developer.apple.com -> Keys). |
   | `APNS_KEY_ID` | Key ID of that key: developer.apple.com -> Keys (also in the `AuthKey_<id>.p8` file name). |
   | `APNS_TEAM_ID` | `TLTJ8262D5` |
   | `PORT` | Do not set. |

   Without the full `APNS_*` triple the relay still starts, but sends no
   pushes. Saving variables triggers a redeploy.
5. **Liveness check:** `curl https://<domain>/healthz` -> `{"ok":true}`.
   Railway uses the same path as the deploy gate (`healthcheckPath`): a new
   deploy receives traffic only after it answers 200. `/healthz` does not
   touch the database; a broken `DATABASE_URL` fails earlier, at boot
   (`migrate()`), and the deploy is marked failed.
6. **Check the integration** (app contract, see CONTRACT.md). Any UUID works
   for the install id; the first secret seen for it is trusted (TOFU):

   ```sh
   BASE=https://<domain>
   ID=$(uuidgen); SECRET=test-secret-$(openssl rand -hex 8)
   curl -i -X POST "$BASE/v1/live-activities" \
     -H "X-Install-Id: $ID" -H "Authorization: Bearer $SECRET" \
     -H "Content-Type: application/json" \
     -d '{"activityId":"smoke-1","pushToken":"'$(openssl rand -hex 32)'",
          "environment":"sandbox","provider":"gitlab",
          "target":{"gitlab":{"projectID":1,"pipelineID":1}},
          "attributes":{"projectPath":"smoke/test","ref":"main",
                        "pipelineNumber":1,"webURL":"https://example.com"}}'
   # expect: 200 {"hookURL":"<PUBLIC_BASE_URL>/v1/hooks/<ID>/<token>"}
   curl -i -X DELETE "$BASE/v1/live-activities/smoke-1" \
     -H "X-Install-Id: $ID" -H "Authorization: Bearer $SECRET"
   # expect: 204
   ```

   `hookURL` must start with the generated domain; if it starts with
   `http://localhost`, `PUBLIC_BASE_URL` is missing. A wrong secret for a
   known install id gives `401`.
7. **Rollback:** Deployments tab -> pick the previous successful deploy ->
   `Redeploy`. Variables are not rolled back with it.

Notes:

- **Changing `HOOK_SECRET` breaks every configured webhook** (the tokens are
  derived from it). The app re-creates them on the next tracked pipeline, but
  until then Git hosts get `204`s with no effect and Live Activities stop
  updating in the background. Rotate only on purpose.
- **Zero-downtime deploys:** `overlapSeconds` = 20 keeps the old instance up
  after the new one is healthy; then SIGTERM, and `drainingSeconds` = 30 until
  SIGKILL. `src/index.ts` closes the HTTP server and the pool on SIGTERM and
  force-exits after 25 s, i.e. before the 30 s limit.
- **Where Railway looks for `railway.json` (docs.railway.com).** The monorepo
  guide states that the config file does **not** follow the Root Directory:
  its path must be given as an absolute path from the repository root in
  the service settings (example in the docs: `/backend/railway.toml`), hence
  `/relay/railway.json`. Without it Railway would look for `railway.json` at
  the repo root and ignore this file (the healthcheck and drain settings
  would then have to be entered in the dashboard). With Root Directory =
  `relay` the source directory is `relay/`, and the Dockerfile guide says
  Railway looks for `Dockerfile` "at the root of the source directory", so
  `dockerfilePath` is plain `Dockerfile` (equal to the default, so the build
  works even if the config file is not picked up). Pages:
  <https://docs.railway.com/deployments/monorepo>,
  <https://docs.railway.com/builds/dockerfiles>,
  <https://docs.railway.com/config-as-code/reference>.
- **Config as Code is marked deprecated** on docs.railway.com ("existing
  files keep working for legacy services until 2027-01-01"; the docs also say
  new services cannot opt in). If the **Config file path** field is not
  offered for the new service, enter the same values in the dashboard:
  Healthcheck Path `/healthz`, Healthcheck Timeout `120`, Overlap `20`,
  Draining `30`, Restart Policy `On Failure` (10 retries).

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
