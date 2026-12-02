# Bitbucket provider — research

Status: research only (no provider code), 2026-11-20. Target: Bitbucket
Cloud (`bitbucket.org`, REST API 2.0, `https://api.bitbucket.org/2.0`).
Bitbucket Data Center/Server is a different API and out of scope.

Sources: the official OpenAPI spec (`https://api.bitbucket.org/swagger.json`,
176 paths), the Bitbucket Cloud changelog, Atlassian support/developer
community posts, and live unauthenticated requests against the public
`atlassian/aui` repo. Items marked **[unverified]** were not confirmed
against an authenticated account.

Format mirrors `GITHUB_PROVIDER_SPIKE_PLAN.md`: questions with verdicts,
wire contracts, differences, seam findings.

## Headline findings

1. **Auth is the make-or-break decision.** App passwords are dead
   (2026-06-09). OAuth consumers need a client secret (no PKCE, no public
   clients found), which a shipped iOS binary cannot keep secret. The
   realistic MVP path is a **scoped API token** (Basic `email:token` or
   `Bearer`), like the GitHub PAT flow.
2. **No cross-workspace listing.** `GET /repositories`,
   `GET /user/permissions/repositories` and `/pullrequests/{user}` are
   removed (CHANGE-2770; live: 404). Repos must be enumerated as
   `/user/workspaces` → `/repositories/{workspace}` per workspace.
3. **No Issues API.** The native issue tracker and its API were removed
   2026-08-20 (CHANGE-3071; live: `410 Gone`). Wikis are gone too. Bitbucket
   work items now live in Jira. The issues vertical cannot exist.
4. **No integer ids.** Repositories/users/workspaces are identified by
   brace-wrapped UUID strings (`{585074de-…}`) and `workspace/slug`. The
   neutral `Project.id: Int` has no natural source (see Seam findings).
5. **No blame API** (spec has zero `blame` hits) — hide it, same as GitHub.
6. **Pagination cursors are opaque** on some endpoints (`page=ByUK` on
   `src`). Follow `next`; never build `page=N` URLs.

## Q1 — Authentication

| Method | Status | Fit for iOS |
|---|---|---|
| App password (Basic) | Creation disabled 2025-09-09; **stopped working 2026-06-09** | Dead |
| **API token** (Basic `email:token`, or `Authorization: Bearer <token>` since 2026-08-18) | Current personal-credential path; must be created *with scopes*, has an expiry | **MVP choice** |
| OAuth 2.0 consumer (authorization code) | Supported; token exchange uses `-u client_id:secret` | Needs a secret; no PKCE/public-client evidence |
| Repository/project/workspace access token | Bearer; scoped to one resource, belongs to the resource not a person | Too narrow for "my repos" |
| Forge/Connect | Marketplace-app models | N/A |

### API tokens (recommended for the first cut)
- Created at Atlassian account → Security → "Create API token with scopes",
  app = Bitbucket. Name, expiry, scopes. Shown once.
- REST auth: `Basic base64("<atlassian-email>:<token>")` **or**
  `Authorization: Bearer <token>` (changelog 2026-08-18) — Bearer needs no
  email, which simplifies the sign-in form to one field. **[unverified:**
  that Bearer works on every endpoint used below; verify with a real token
  first**]**
- Git over HTTPS uses a different username (Bitbucket username or
  `x-bitbucket-api-token-auth`) — irrelevant to a REST-only client.
- Scopes use the form `read:<resource>:bitbucket`. Spec `x-atlassian-
  oauth2-scopes` per endpoint (read horizon): `read:user:bitbucket`
  (`/user`), `read:workspace:bitbucket` (`/user/workspaces`),
  `read:repository:bitbucket` (repos, src, commits, refs, diff),
  `read:pullrequest:bitbucket` (PRs; name from Atlassian scope naming —
  **[unverified]** against the scope picker).
- Identity for display: `GET /user` → `{ uuid, display_name, nickname,
  account_id, links.avatar.href }`. There is **no `username`** on the user
  object (removed for privacy); `nickname` is the display handle.

### OAuth 2.0 (follow-up, blocked on the secret problem)
- Authorize `https://bitbucket.org/site/oauth2/authorize`, token
  `https://bitbucket.org/site/oauth2/access_token`. Consumers are created
  per workspace (Workspace settings → OAuth consumers); the consumer
  secret is required for the code exchange.
- Access token lifetime 2 h. Since 2026-05-04 refresh tokens **rotate**:
  every refresh returns a new refresh token and the old one dies shortly
  after; unused refresh tokens expire after 3 months. Tokens go only in
  the `Authorization: Bearer` header (not query/body).
- Consequence: a persistent-refresh flow must write the new refresh token
  to the Keychain atomically after *every* refresh (the existing GitLab
  `synchronizeRefreshedSession` path already does this shape of thing —
  reuse it, don't fork it).
- No PKCE or public-client support found in current docs (only Data
  Center has it). Options if OAuth is wanted: (a) ship the secret in the
  app (extractable — acceptable only if the user accepts that risk and the
  consumer is least-privilege), (b) a tiny token-exchange proxy that holds
  the secret (needs hosting; the push-backend spike E6 may already
  introduce one), (c) implicit grant (no refresh token; 2 h sessions).
  Also each Bitbucket user would need *their own* consumer if we avoid a
  shared secret — poor UX. **Recommendation: API token first; revisit
  OAuth only if a backend appears.**

### Rate limits
- 1,000 req/h per user for authenticated calls (rolling hour), 60/h per IP
  unauthenticated; not part of the API contract.
- `X-RateLimit-*` headers are documented only for access-token/Forge
  traffic; none appeared on public unauthenticated calls. Treat **429** as
  the signal (map to the neutral rate-limit error); honor `Retry-After` if
  present **[unverified]**.
- 1,000/h is tight: listing repos across N workspaces + per-repo calls
  burns it. Cache aggressively; avoid per-row detail fetches.

## Q2 — Error model

Errors: `{"type":"error","error":{"message","detail","data"}}`.

| HTTP | Meaning |
|---|---|
| 401 | bad/expired/under-scoped token |
| 403 | private repo without access / missing scope |
| 404 | not found (also *no-API-at-URL* for removed endpoints) |
| 410 | deprecated/removed functionality (`CHANGE-xxxx`, with `Sunset` header and `announcement_url`) |
| 429 | rate limited |
| 555 | diff/diffstat/deep `src` recursion timed out (Bitbucket-specific) |

Maps cleanly onto the existing `GitLabAPIError` cases (as GitHub did),
plus `410`/`555` → `http(status,message)`. A removed-feature `410` should
surface as "not available on Bitbucket", not as a generic failure.

## Q3 — Pagination

**Verdict: fits `GitLabResourcePage` (`items` + `nextPageURL`) as-is.**

Envelope: `{ pagelen, page?, size?, next?, previous?, values[] }`.
Default `pagelen` 10, max 100 (some endpoints differ — `src` listing
honored `pagelen=40` live). `size` is optional and sometimes absent (it is
expensive; do not depend on it). `next` is a full URL — **opaque**: `src`
returned `…&page=ByUK`, commits return `page=2`. Never construct pages.
Use `pagelen=100` for lists.

## Q4 — Blame
No blame endpoint in REST (0 hits in the spec). Hide the affordance when
`providerID == "bitbucket"`.

## Q5 — Diffs
- Commit/compare diff: `GET /repositories/{ws}/{slug}/diff/{spec}` returns
  a **raw git-style unified diff** (`text/plain`), one document, not
  paginated, `555` on timeout. Single commit spec diffs against the first
  parent; `a..b` is reversed vs `git diff` order (first = changes to
  preview). Params: `context`, `path` (repeatable), `ignore_whitespace`,
  `binary`, `renames`, `topic`. **`merge=true` was removed 2026-09-04 —
  use `topic`.**
- Per-file metadata: `GET …/diffstat/{spec}` → `{ status (added|removed|
  modified|renamed), lines_added, lines_removed, old{path}, new{path} }`,
  paginated.
- This differs from GitHub (`files[].patch` per file) and GitLab
  (`diffs[].diff` per file): Bitbucket gives one raw blob that must be
  **split per file** (`diff --git` headers) before feeding
  `GitLabDiffFile`, or fetch `diff` with `?path=` per file after
  `diffstat`. Prefer: diffstat for the file list + one raw diff split on
  `diff --git`.
- PR diff: `GET …/pullrequests/{id}/diff` and `/diffstat`.

## Q6 — CI
Bitbucket Pipelines (`/pipelines`, `/pipelines/{uuid}`) — a UUID-keyed
model with `state`/`result`, build numbers, no GitLab-style stages.
Per-commit/PR **build statuses** (`/commit/{hash}/statuses`,
`/pullrequests/{id}/statuses`, states `SUCCESSFUL|FAILED|INPROGRESS|
STOPPED`) are the cheap CI signal and what a PR checks row needs.
Out of the read-only horizon.

## Wire contracts (read-only horizon)

All verified against the swagger spec; shapes marked **live** were also
confirmed against `atlassian/aui`. Decode tolerantly (optionals), as for
GitHub.

### Workspaces — `GET /user/workspaces`
`values[] { type:"workspace_access", administrator: Bool, workspace {
type, uuid, slug, name?, links } }`. Filter `?administrator=`. Paginated.
This is the **only** way to discover where the user's repos live.

### Repo list — `GET /repositories/{workspace}?role=&q=&sort=`
- `role`: `member|contributor|admin|owner` (narrows to the user's access
  level per repo). What an unfiltered call returns for a non-member
  (public repos?) is **[unverified]** — see Open questions.
- `sort=-updated_on` for recency; `q` for BBQL filters
  (e.g. `name ~ "foo"`).
- Item (**live**): `uuid` (braced), `slug`, `full_name`
  (`workspace/slug`), `name`, `description`, `is_private`, `language`,
  `scm:"git"` (Mercurial support is gone), `size`, `created_on`,
  `updated_on`, `mainbranch { name }` (default branch — **may be
  absent** for empty repos), `owner {uuid, display_name, links.avatar}`,
  `workspace {slug, uuid, name}`, `project {key, name}`,
  `links { html, avatar, clone[], commits, branches, tags, source }`,
  `parent` (fork), `has_issues`/`has_wiki` (now meaningless),
  `fork_policy`.
- **Missing vs GitLab/GitHub:** no star count, no open-issues count, no
  `archived`/topics. Bitbucket has *watchers*, not stars. `starCount`
  → 0; hide the Star button (or map to watch — `GET/PUT
  /repositories/{ws}/{slug}/watchers`, **[unverified]** semantics).
- Slug may contain only lowercase/`-`/`_`; `full_name` is the natural key.
- Avatar: `links.avatar.href` (may be a redirecting image URL).

### Repo — `GET /repositories/{workspace}/{repo_slug}`
Same object. `403` private/no access, `404` missing.

### Source tree / file — `GET …/src/{commit}/{path}`
- `{commit}` accepts a branch name, tag or hash. Root: `…/src/master/`
  (trailing slash; `…/src` alone resolves to the main branch).
- **Directory** → paginated `values[]` of `{ type:"commit_directory"|
  "commit_file", path, commit{hash}, links{self,meta} }`. Files also
  carry `size`, `attributes[]` (`link|executable|subrepository|binary|
  lfs`), `mimetype` (usually null), `escaped_path` (**live**). Directories
  have no `size`. Non-recursive by default; `?max_depth=N` recurses (can
  `555`). Lazy per-directory expansion = same decision as GitHub.
- **File** → **raw bytes** (`content-type` from extension — usually
  `text/plain` — no charset, ETag present, `Content-Disposition:
  attachment`). `?format=meta` → `commit_file` JSON incl. `size` — use as
  the cheap HEAD (check size/binary before downloading).
  `?format=rendered` → HTML for markdown/rst-like files (`.md`,
  `.markdown`, …) — usable but the existing markdown pipeline prefers raw.
- **LFS files** answer **301** to Atlassian media storage — the
  transport must follow redirects and **must not forward `Authorization`
  to the redirect host** **[unverified]** (default `URLSession` strips it
  cross-origin; verify).
- Submodule: entry `attributes` contains `subrepository`; its "content"
  is the target SHA. Symlink: `link`, content is the target path.
- Readme: no readme endpoint. Probe the root listing for
  `README.md|README|readme.md|README.rst|…` (case-insensitive) and fetch
  raw — one extra request vs GitHub's `/readme`.

### Commits — `GET …/commits[/{revision}]?path=&include=&exclude=&pagelen=`
- Without a revision it behaves like `git log --all`; for a branch view
  use `…/commits/{branch}` **or** `?include=<branch>`. (Footgun: omitting
  both silently mixes all branches.)
- `path=` filters by file or directory (file history for free), but the
  result "may no longer be a DAG". Rename-following variant:
  `GET …/filehistory/{commit}/{path}` (`?renames=false` to disable).
- Item (**live**): `hash`, `date`, `message` (full body), `summary
  {raw, markup, html}` (rendered; ignore), `author { raw: "Name <email>",
  user? { uuid, display_name, nickname, account_id, links.avatar } }`,
  `parents[] {hash}`, `links { html, diff, patch, statuses, comments }`,
  `repository`. **`author.user` is optional** (unlinked email) —
  fall back to parsing `author.raw`; `committer` is not returned by this
  list. `date` is ISO 8601 with offset (`+00:00`) — current
  `ISO8601DateFormatter` strategy needs `withInternetDateTime` and
  fractional seconds as optional.
- Detail: `GET …/commit/{hash}` (note singular `commit`).
  Abbreviated 12-char hashes appear in PR/merge fields; list items give
  full 40-char hashes.

### Branches / tags
- `GET …/refs/branches?q=name ~ "x"&sort=` → `{ name, target{hash,
  date,author,message}, merge_strategies[], default_merge_strategy,
  links }`. **No `protected` flag** (branch restrictions are a separate
  endpoint). Default branch comes from the repo's `mainbranch.name`.
- `GET …/refs/tags` → `{ name, message, date, tagger{raw,user?},
  target{commit} }` — richer than GitHub (has message/tagger/date).
  `sort=-name` uses natural sort; the default is lexicographic.
- `GET …/refs` lists both. `?sort=-target.date` for recency (branches).

### Pull requests (for the later MR vertical)
- `GET …/pullrequests?state=OPEN|MERGED|DECLINED|SUPERSEDED` (repeat
  `state`; default **OPEN only**). **No cross-repo/workspace feed**; the
  per-user feed is `GET /workspaces/{ws}/pullrequests/{selected_user}`
  (one workspace at a time; `{selected_user}` = uuid or account id).
- Item (**live**): `id` (Int, per-repo), `title`, `description`, `state`,
  `draft`, `author` (user or `app_user` for bots), `source`/`destination
  {branch{name}, commit{hash 12-char}, repository}`, `merge_commit`,
  `close_source_branch`, `closed_by`, `reviewers[]`, `participants[
  {role, approved, state}]`, `comment_count`, `task_count`, `queued`,
  timestamps, `links {…approve, request-changes, merge, decline,
  diffstat, statuses, mergeability_checks}`.
- Actions: `POST …/approve` (DELETE to unapprove), `…/request-changes`,
  `…/merge` (async: may return a task id → poll `merge/task-status/{id}`),
  `…/decline`, `…/comments` (inline comments carry `inline {path, from,
  to}`), `…/tasks`, `…/mergeability/checks` — GitLab "readiness" analog.
- Closest conceptual match to GitLab MRs; **states differ** (no
  `locked`; `SUPERSEDED` has no GitLab equivalent).

## Differences vs GitLab / GitHub

| Concern | GitLab | GitHub | Bitbucket Cloud |
|---|---|---|---|
| Auth | OAuth/PAT | PAT/Device Flow | **API token**; OAuth needs a client secret |
| Repo id | Int id | Int id + `full_name` | **UUID string + `workspace/slug`** |
| Repo discovery | `/projects?membership` | `/user/repos` | **`/user/workspaces` → `/repositories/{ws}` per workspace** |
| Pagination | `X-Next-Page`/Link | `Link` | JSON `next` URL (opaque cursors) |
| Max page size | 100 | 100 | 100 (default 10) |
| Stars | yes | yes | **none** (watchers) |
| Issues | yes | yes | **removed (410)** |
| Blame | REST | none | **none** |
| Commit diff | per-file `diffs[]` | `files[].patch` | **one raw unified diff + diffstat** |
| Tree | `/repository/tree` | `/git/trees` or `/contents` | `/src/{ref}/{path}` (dir=JSON, file=raw) |
| Readme | in project payload | `/readme` | none — probe root listing |
| Branch `protected` | in list | in list | **not in list** |
| Rate limit | ~per-instance | 5,000/h | **1,000/h** |
| Dates | ISO 8601 | ISO 8601 `Z` | ISO 8601 with `+00:00` |
| Merge-request noun | MR | PR | PR (`SUPERSEDED` state) |

## Seam findings (what a Bitbucket provider hits)

Builds on the seam inventory in `GITHUB_PROVIDER_SPIKE_PLAN.md` (still
valid: protocols speak `GitLabSessionClientError`, `GitLabResourcePage`,
etc.). Bitbucket-specific blockers on top:

1. **`Project.id: Int` has no source** (`Core/Model/Project.swift:11`).
   GitHub got by with an in-memory `repoID → full_name` resolver because
   it *has* numeric ids. Bitbucket has none. Options:
   (a) derive a stable `Int` hash from the repo UUID (e.g. first 8 bytes
   of the UUID) and keep an in-memory `Int → workspace/slug` resolver
   (collision-resistant enough in practice, still a shim);
   (b) the proper fix — make `Project.id` a provider-scoped opaque
   identifier (String/Hashable) — a Phase B/C change that touches every
   projects-vertical consumer. Decide before any Bitbucket coding; (a) is
   spike-grade only.
2. **`GitLabAccountID {host, userID: Int}`** (`GitLabAccount.swift:3`)
   — Bitbucket users are UUID strings, so the Keychain key
   `SHA256("siteURL\nuserID")` cannot be derived from an integer. Needs
   the same provider-neutral account identity Phase C plans (see
   `PROVIDER_ABSTRACTION_PLAN.md`). Spike shim: hash the UUID to an
   `Int`, with the provider mixed into the identity.
3. **`GitLabStoredSession.providerID`** (already added for GitHub,
   tolerant-decoded) → add `"bitbucket"`; PAT-style credential carries
   `email` + token (or just a Bearer token). `GitLabHost` is
   `https://bitbucket.org` (API host `api.bitbucket.org` — two hosts;
   keep the API host inside the REST client, not the session).
4. **Two-level repo list.** The projects vertical assumes one paged
   `loadProjects`; Bitbucket needs a workspace fan-out (N+1 requests,
   1,000/h budget). Cache the workspace list; load per-workspace pages
   lazily or merge-sort by `updated_on`.
5. **Source viewer** (`GitLabSourceDocument`) fits: raw bytes from `src`
   feed it unchanged; use `format=meta` `size`/`attributes` for the
   size/binary gate instead of downloading.
6. **Diff renderer** expects per-file diffs → split Bitbucket's raw
   unified diff on `diff --git` boundaries (see Q5).
7. **Sign-in UI.** The landing page already has a Bitbucket placeholder
   row (`oauth.bitbucket`, "Coming soon"). Real flow = PAT-style sheet
   with provider preselected (as GitHub's), fields: Atlassian email +
   API token, scope hint `read:repository:bitbucket`,
   `read:workspace:bitbucket`, `read:user:bitbucket` (+
   `read:pullrequest:bitbucket` later). Setup link: Atlassian account
   Security → API tokens. Bitbucket brand mark asset is missing — the
   placeholder uses an SF Symbol; add a proper mark (check Atlassian
   brand/trademark rules first, as with `GitHubMark`).

## Suggested read-only horizon (v1, mirrors the GitHub spike)

API-token sign-in → `GET /user` → `GET /user/workspaces` →
`GET /repositories/{ws}?sort=-updated_on` → `src` tree/file (+`format=meta`
size gate) → `commits` (+`path` file history) → `refs/branches|tags`.
Then (v1.1) commit diff via `diffstat` + raw `diff`, then pull requests
(state filter, per-repo), then OAuth if a token-exchange backend exists.
Out of scope: issues (removed), blame, stars, Pipelines, code search
(`/search/code` for user/team deprecated; replacement is
`POST /workspaces/{ws}/codesearch`).

## Open questions — verification log (LSDGM-22, 2026-11-26)

Checked WITHOUT a Bitbucket token (none available): official OpenAPI spec,
live unauthenticated requests against the public `atlassian/aui`, and the
app's own session code. Items that need a real token stay open.

| # | Question | Status |
|---|---|---|
| 1 | Bearer works on all endpoints incl. raw `src` / `diff` | **CONFIRMED 2026-12-02 with a real token (Bearer only, no email):** 200 on `/user`, `/user/workspaces`, repo list, `src` (JSON dir, raw file, `?format=meta`), `commits/{branch}`, `refs/branches`, `refs/tags`, `diffstat`, `diff`. Re-run on a **private** repo (`low-skilled-developers/test-repository`, anonymous GET → 404) gave the same 200s incl. raw file, `?format=meta`, `diffstat` and `diff` (`text/plain`, starts with `diff --git`) — Bearer authorizes private content. `Basic email:token` not needed, so the sign-in form is **one field**. Earlier partial evidence: a garbage `Bearer` gets a *structured* 401 (`{"type":"error","error":{"message":"Token is invalid, expired, or not supported for this endpoint."}}`, `WWW-Authenticate: OAuth`), so the scheme is recognized; a garbage `Basic` gets an empty `text/plain` 401. The spec declares only `basic`/`oauth2`/`api_key` — Bearer-for-API-tokens rests on the changelog alone |
| 2 | Scope names | **Confirmed from spec** (`x-atlassian-oauth2-scopes`): `/user` → `read:user:bitbucket`; `/user/workspaces` → `read:workspace:bitbucket`; repos, `src`, `commits`, `refs/*`, `diff`, `diffstat`, `commit/{h}` → `read:repository:bitbucket`; `pullrequests` → `read:pullrequest:bitbucket`. **Stage 1 needs exactly three scopes** (user, workspace, repository). Picker labels **confirmed 2026-12-02** against the token-review screen: exactly `read:user:bitbucket`, `read:workspace:bitbucket`, `read:repository:bitbucket`. A token with these three got **403** on `pullrequests` with body `{error:{message:"Your credentials lack one or more required privilege scopes.", detail:{required:["read:pullrequest:bitbucket"]}}}` — the missing scope is named in the body, so the UI can say which scope to add |
| 3 | `/user` fields under API-token auth | **CONFIRMED 2026-12-02**: keys `uuid` (braced `{…}`), `account_id`, `display_name`, `nickname`, `username`, `account_status`, `created_on`, `has_2fa_enabled`, `is_staff`, `location`, `type`, `links{avatar,hooks,html,repositories,self,snippets}`. **Correction: `username` IS present** (non-empty, equal to `nickname` here) — the earlier "no `username`" note was wrong for token auth. `/user/workspaces` → `values[{administrator,type,workspace}]`, envelope `{page,pagelen,size}` |
| 4 | LFS 301 drops `Authorization` | **OPEN — needs token + an LFS repo** |
| 5 | `role=member` + `sort=-updated_on` | **CLOSED 2026-12-02 (for our use):** on a populated own workspace `role=member` and the unfiltered list both return the single private repo (1 vs 1), so repos of the user's *own* workspaces need no `role` filter (the private repo appears unfiltered). Repos of workspaces the user does not belong to are not listed at all — we only walk `/user/workspaces`. Anonymous `role=member` returns an empty list (`size: 0`), i.e. the role filter keys off the caller's membership. Anonymous `/repositories/{ws}` itself lists public repos (HTTP 200) |
| 6 | Token expiry UX | Error shape known (see below); expiry path still to build. Max token lifetime not documented |
| 7 | Rate-limit headers / 429 | **No `X-RateLimit-*` on public OR authenticated (Bearer) traffic** (checked 2026-12-02 across ~12 requests). 429/`Retry-After` not triggered (deliberately not hammered) — treat 429 as the only signal |

### Facts established

- **Page size**: `pagelen=100` → 100 items; `pagelen=101` or `500` →
  **HTTP 400 `Invalid pagelen`**. Never exceed 100. `next` is a plain
  `…?pagelen=2&page=2` URL on repo lists (opaque cursors elsewhere).
- **Error bodies are NOT always JSON** — the decoder must tolerate empty /
  non-JSON bodies:

  | Case | Status | Content-Type | Body |
  |---|---|---|---|
  | `/user` without auth | 401 | `text/html` | empty; `WWW-Authenticate: BitbucketCustom` |
  | garbage `Basic` | 401 | `text/plain` | empty |
  | garbage `Bearer` | 401 | `application/json` | `{type:"error", error{message}}` |
  | missing repo | 404 | `application/json` | `{type:"error", error{message}}` ("may not have access … or no longer exists") |
  | removed API (issues) | **410** | `application/json` | `error.message = "CHANGE-3071 - Functionality has been deprecated"`, `error.data.announcement_url`; header `Sunset: Fri, 21 Aug 2026 00:00:00 UTC` |

  So 404 is indistinguishable between "no access" and "gone" (same as GitHub).
  For 410 the UI should say "not available on Bitbucket", keyed on status,
  not on the message text.
- **Raw file**: `Content-Type: text/plain`, `ETag`, `Content-Length` — and
  **no `Content-Disposition`** (correction to the Source tree section above).
- **`?format=meta`** → `{path, commit, type:"commit_file", attributes[],
  escaped_path, size, mimetype, links, has_malware_warning}`. `size` and
  `attributes` are the size/binary gate; `has_malware_warning` is new and
  worth surfacing.
- **Branches**: keys `default_merge_strategy, links, merge_strategies, name,
  sync_strategies, target, type` — **no `protected`** (confirmed). `target`
  is a full commit object (`author, date, hash, message, parents, …`).
- **Repo object**: `mainbranch:{name,type}` present (default branch),
  `has_issues:false`, `has_wiki:false` on `aui`, plus `size`, `language`,
  `project`, `owner`, `workspace`, `parent`, `website`,
  `enforced_signed_commits`.
- **Diff**: `diffstat` item = `{lines_added, lines_removed, new, old,
  status, type}`; `diff/{h}` = `text/plain` starting with `diff --git`
  (splits per file as planned in Q5).

### Session compatibility (Q6 / seam findings 2–3, checked against code)

**No blocker.** Verified in code:

- Keychain key = `SHA256("\(host.siteURL)\n\(userID)")`, `userID: Int`
  (`GitLabAccount.swift:38`); `GitLabUserSummary.id: Int`; `userID` is
  referenced in **33 files**, so the `Int` shim (not a rewrite) is the right
  stage-1 call — same precedent as GitHub's `spikeGitLabStoredSession()`.
- `providerID` is tolerant-decoded with default `"gitlab"`; adding
  `"bitbucket"` needs no migration.
- Host maps cleanly: session host `https://bitbucket.org`, API host
  `api.bitbucket.org` kept inside the REST client.
- **Pitfall to avoid:** derive the `Int` from the user UUID with a
  *stable* digest (e.g. first 8 bytes of `SHA256(uuid)`, masked to a
  non-negative `Int`). Swift's `hashValue` is **randomized per process** and
  would change the Keychain key on every launch, orphaning the stored token.
  The same rule applies to the repo-UUID → `Project.id` shim.

### Still open after the token run (none blocks stage-1 coding)

- **LFS 301 + `Authorization` stripping** — needs an LFS repo; revisit only
  if LFS files matter (stage 1 can show "LFS file" from `attributes`).
- **429 / `Retry-After`** — not provoked (deliberately not hammered).
- **Empty repo** — `mainbranch` is expected to be absent; not exercised
  (the test repo has commits).
- **Token expiry UX** — error shape known (structured 401); the token used
  for this run expires 2027-12-01.

## Reference links

- REST API: https://developer.atlassian.com/cloud/bitbucket/rest/
- OpenAPI: https://api.bitbucket.org/swagger.json
- Changelog: https://developer.atlassian.com/cloud/bitbucket/changelog/
- API tokens: https://support.atlassian.com/bitbucket-cloud/docs/using-api-tokens/
- OAuth: https://support.atlassian.com/bitbucket-cloud/docs/use-oauth-on-bitbucket-cloud/
- OAuth/auth changes (rotating refresh tokens):
  https://community.developer.atlassian.com/t/oauth-2-0-and-api-authentication-changes-for-bitbucket-cloud/99003
- Rate limits: https://support.atlassian.com/bitbucket-cloud/docs/api-request-limits/
- App password deprecation:
  https://www.atlassian.com/blog/bitbucket/bitbucket-cloud-transitions-to-api-tokens-enhancing-security-with-app-password-deprecation
