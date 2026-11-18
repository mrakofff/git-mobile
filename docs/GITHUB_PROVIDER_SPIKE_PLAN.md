# GitHub provider spike — research & findings

Status: spike (LSD-769), 2026-11-16. Read-only horizon:
PAT sign-in → repo list → file tree → file source → commits.

Research questions from the task plan, each with a verdict and the
consequences for the spike. Wire contracts checked against
docs.github.com REST v3 (apiVersion `2022-11-28`, the current default;
`X-GitHub-Api-Version` header optional — omit it and behavior matches
2022-11-28).

## Q1 — Error model (provider-neutral error)

**Verdict: need a minimal `ProviderSessionError` in the spike.**

GitHub REST errors are JSON `{ message, documentation_url, status }`.
Useful mapping for the spike:

| HTTP | Meaning for the UI |
|---|---|
| 401 | bad/expired PAT → sign-in error |
| 403 | rate limit exhausted (`x-ratelimit-remaining: 0`) or forbidden |
| 404 | not found (also: no access with a fine-grained PAT) |
| 304 | cached (ETag, optional optimization) |

All providers can map to the same mini-error: `unauthorized`,
`forbidden`, `notFound`, `network(underlying)`, `http(status, message)`.
Full unification with `GitLabSessionClientError` is out of spike scope
(see Seam findings below).

## Q2 — Pagination (GitHub Link header vs GitLab X-Next-Page)

**Verdict: the existing `GitLabResourcePage<Item>` shape
(`items` + `nextPageURL`) fits GitHub as-is.**

- GitHub paginates with the RFC 5988 `Link` response header:
  `<https://api.github.com/user/repos?per_page=30&page=2>; rel="next"`.
  Follow `rel="next"`; do not increment `page` manually (repos can
  appear/disappear between pages).
- `per_page` max is 100 everywhere (`/user/repos`, branches, tags,
  commits). Default 30.
- The neutral page wrapper needs no change: `nextPageURL` maps from
  the parsed Link header or `nil` when there is no `rel="next"`.

## Q3 — Blame

**Verdict: no REST blame, no GraphQL blame — hide the button for GitHub.**

- REST v3 has no blame endpoint.
- GraphQL v4 has **no Blame type in the schema either** (long-standing
  feature request; only HTML blame on github.com).
- Spike decision: hide/skip the blame affordance when
  `providerID == "github"`. Follow-up if blame ever matters: scrape HTML
  (fragile) — not recommended.

## Q4 — Commit diff

**Verdict: diff is cheap to add later; keep it out of spike v1.**

- `GET /repos/{owner}/{repo}/commits/{sha}` returns
  `files[] { filename, previous_filename, status (added|removed|
  modified|renamed|changed), additions, deletions, patch }`.
- `patch` is a unified-diff text string, `null` for binaries and for
  diffs above the size cap; up to 300 files default (3000 with
  `per_page` on that endpoint).
- Mapping to a neutral diff form is the same "array of
  {oldPath, newPath, diffText, added/renamed/deleted}" shape GitLab's
  `diffs[].diff` produces — a straightforward Phase B inc.3 concern,
  deferred with the rest of diff neutralization.

## Q5 — CI (Actions) for the pipelines vertical

**Verdict: out of read-only horizon; recorded for the follow-up doc.**

GitHub Actions has a different model than GitLab CI (workflow runs /
jobs vs pipelines/jobs with stages). If/when the Pipelines vertical is
neutralized, the entry point is `GET /repos/{owner}/{repo}/actions/
runs`. No spike work.

## GitHub REST contracts (read-only horizon)

Verified shapes for the wire DTOs (`GitHubRepository`,
`GitHubCommit`, `GitHubTreeEntry`, `GitHubBranch`). Tolerant decoding
throughout (rule: optional fields unless listed as required).

### Auth
- Header: `Authorization: Bearer <PAT>`.
- Minimal scopes: classic PAT `repo` (or `public_repo` for
  public-only); fine-grained PAT `Contents: read` + `Metadata: read`.
- Rate limit: 5,000 req/h authenticated. Not a spike concern.
- `x-ratelimit-remaining: 0` + 403 → rate-limit error.

### Repo list — `GET /user/repos`
- Params: `visibility=all`, `affiliation=owner,collaborator,
  organization_member`, `sort=pushed|updated`, `per_page=100`,
  optional `page`. Never mix `type` with `affiliation`/`visibility`
  (HTTP 400).
- Item fields used: `id` (Int), `name`, `full_name`, `owner
  {login, avatar_url}`, `private`, `html_url`, `description`,
  `language`, `stargazers_count`, `default_branch`, `pushed_at`,
  `updated_at`, `fork`, `archived`, `topics`, `open_issues_count`.
  `description`/`language` optional; the rest present in list
  responses.
- No `readme` field or URL in the repo payload — readme is always its
  own request.

### Readme — `GET /repos/{owner}/{repo}/readme?ref=`
- Default Accept → JSON `{ name, path, sha, size, encoding="base64",
  content, html_url, download_url }`; base64 content contains `\n`s —
  strip whitespace before `Data(base64Encoded:)`.
- `Accept: application/vnd.github.raw+json` → raw markdown body
  (preferred for the existing markdown pipeline).
- ≤1MB full response; >100MB unsupported (403).

### File tree
- `GET /repos/{owner}/{repo}/git/trees/{ref}?recursive=1` → `{ sha,
  truncated, tree[] }` with `path` (full), `mode`, `type`
  (`blob`|`tree`|`commit` — commit = submodule), `sha`, `size`
  (Int?, null for tree/submodule).
- `truncated: true` above 100k entries / 7MB — the payload is
  incomplete and not paginated. **Spike decision: fetch without
  `recursive`, expand directories lazily** via the per-directory
  request below (matches the file-browser interaction model anyway).
  - Per-directory: `GET …/git/trees/{tree_sha}` (same array shape), or
    `GET /repos/{owner}/{repo}/contents/{path}?ref=` → dir answers are
    an **array** of `{ type: file|dir|symlink|submodule, name, path,
    sha, size, download_url }` (file answers are a single object with
    base64 `content` — different shape, needs separate Decodable or
    `Accept: application/vnd.github.object+json` for a unified
    `.entries` object).

### File source
- `GET /repos/{owner}/{repo}/contents/{path}?ref=` with
  `Accept: application/vnd.github.raw` → raw bytes. Limits: ≤1MB full
  JSON/raw; 1–100MB raw only; >100MB 403.
- Blob API `GET /repos/{owner}/{repo}/git/blobs/{sha}` (git blob sha
  from tree/contents) — base64 JSON ≤1MB, `Accept:
  application/vnd.github.raw` for bigger. Use when sha is already
  known; path-based contents fetch is the default.
- Markdown files can also be fetched as pre-rendered HTML via
  `Accept: application/vnd.github.html+json`.

### Commits — `GET /repos/{owner}/{repo}/commits?sha=&path=&per_page=`
- `sha` param = branch/tag/sha; `path` filters by file (file-history
  view for free). max `per_page` 100. Link-header pagination same as
  repo list.
- Item: `sha`, `commit { author {name, email, date}, committer
  {…}, message }`, top-level `author` / `committer` = GitHub user
  object **or null** (unlinked email) — must be optional in the DTO,
  `html_url`, `parents[] {sha}`.
- `commit.message` includes the full body — no detail fetch needed
  for list rendering.

### Branches / tags
- `GET …/branches` → `{ name, commit {sha}, protected }` —
  `protected` comes in the list. Default branch comes from the repo
  payload (`default_branch`), not this endpoint.
- `GET …/tags` → `{ name, commit {sha}, zipball_url, tarball_url }`.
  No author/date/message (drier than GitLab tags) — tag detail views
  show less; acceptable for the spike.

### Differences vs GitLab (summary)
| Concern | GitLab | GitHub |
|---|---|---|
| Pagination headers | `X-Next-Page` (+ Link) | `Link` rel=next only |
| Blame | REST `files/:path/blame` | none (REST and GraphQL) |
| Diff payload | `diffs[].diff` per commit-diff endpoint | `files[].patch` on commit detail |
| Star | `POST /projects/:id/star` | `PUT /user/starred/{owner}/{repo}` (204) |
| Dates | ISO 8601 with fractional seconds sometimes | ISO 8601 `Z` (fractional on some endpoints) |
| IDs | numeric project id | `full_name` is the natural path key; numeric `id` also present |

## Seam findings (what blocks a second provider today)

Inventory of `Core/Providers/GitProvider.swift` (SessionProviders,
31 fields + gitProvider composition) with exact blockers. Facts only,
no refactor plan — the fix belongs to Phase B/C increments.

### 1. No capability protocol is fully provider-neutral

Every protocol in SessionProviders — including the "neutral" ones
from Phase B inc.1/2 — throws `GitLabSessionClientError` and takes
`GitLabCacheRefreshBehavior` / returns `GitLabResourcePage`/`Event`
types. Model types are neutral; signatures are not.

- **Neutral name, wire types in signatures** (Core/Model/):
  `ProjectResolving`, `ProjectLoading`, `ProjectStarringServing`
  (Project.swift:79/123/164), `CommitLoading` (Commit.swift:158),
  `RepositoryBrowsing`/`RepositorySourceLoading`/
  `RepositoryFileMutating`/`RepositoryLoading` (Repository.swift:399+),
  `HomeDashboardLoading` (Features/Home/HomeDashboardTypes.swift:289).
  Wire leaks per protocol: `GitLabSessionClientError` (all),
  `GitLabCacheRefreshBehavior`, `GitLabResourcePage<Item>` /
  `GitLabResourcePageEvent<Item>` / `GitLabAPIResponseEvent<Value>`,
  `GitLabResponseMetadata`, `GitLabProjectListMode`,
  `GitLabDiffFile` (CommitLoading.loadCommitDiff),
  `GitLabSourceDocument` (RepositorySourceLoading.loadSource),
  `GitLabRepositorySourceLoadError`.
  Even the neutral structs leak: `RepositoryFileRoute
  .markdownResourceID → GitLabMarkdownResourceID` (Repository.swift:297),
  `RepositoryFilePresentation.supportsRenderedMarkdown
  (GitLabSourceDocument)` (:390), `Project.safeWebURL` uses the
  `GitLabWebURL.validated` helper (Project.swift:31). Neutral model
  CodingKeys are GitLab-registered snake case (`short_id`,
  `authored_date`, …).
- **Fully wire** (~25 fields): issueLoader, mergeRequest* (5),
  pipeline* (3), discussion*, reactionService, resourceEditService,
  issueStatusService, issueCreationService, mentionService,
  searchLoader, userService, projectOverviewLoader, todo*, inboxLoader,
  homePipelinesLoader, markdown* (3), avatarImageLoader,
  diffRenderer — all `GitLab*Loading`/`*Serving`/`*Mutating` protocols
  declared in Features/ verticals (Live*Loader/Service files).

### 2. Types a GitHub adapter cannot avoid (read-only horizon)

Required by the neutral protocol signatures even for a pure
repo/tree/source/commits provider:

1. `GitLabSessionClientError` (API/GitLabSessionClient.swift:3) —
   enum, 3 cases: `.api(GitLabAPIError)`, `.refresh(GitLabOAuthRefreshError)`,
   `.insufficientAccess(required:)`. The nested `GitLabAPIError`
   (GitLabAPIError.swift:3) has 13 cases spanning generic HTTP
   concepts (unauthenticated/forbidden/notFound/rateLimited/server/
   http/connectivity/decoding/…). An adapter must *construct* it —
   GitHub errors map into these cases comfortably.
2. `GitLabCacheRefreshBehavior` (API/GitLabAPIResponse.swift:37) —
   2 cases `.ifStale`/`.always`. Trivially satisfyable.
3. `GitLabResourcePage<Item>` / `GitLabResourcePageEvent<Item>` /
   `GitLabAPIResponseSource` / `GitLabResponseMetadata`
   (API/GitLabPaginatedResourceModel.swift, GitLabAPIResponse.swift) —
   page wrap + cache-source metadata. Map GitHub Link-header pagination
   into `nextPageURL`; cache metadata can be network-only in spike.
4. `GitLabProjectListMode` (Features/Projects/GitLabProject.swift:61) —
   recents (`membership` filter) vs starred; GitHub adapter can serve
   both (starred via its starred list or filtered).
5. `GitLabDiffFile` (Features/MergeRequests/GitLabMergeRequestDiff.swift:119)
   — 12 stored fields around a unified diff string per file. GitHub
   `files[].patch` maps in; not exercised in spike v1 (no diff).
6. `GitLabSourceDocument` + `GitLabSourceLanguage` +
   `GitLabRepositorySourceLoadError` (Features/Repository/GitLabSourceDocument.swift)
   — the actual source viewer workhorse (CRLF normalization, 32 KiB
   lines, language detection); provider-agnostic semantically, GitLab
   named by history. Fetching raw bytes from GitHub feeds it unchanged.
7. `GitLabMarkdownResourceID` — via the neutral
   `RepositoryFileRoute.markdownResourceID`; needs a repositoryFile
   case expressing file paths. Fine for GitHub.
8. `GitLabAccountID`/`GitLabHost` — only needed if the provider also
   serves markdown/image/avatar capabilities (accountID-typed
   requests). Not required for the four read-only pillars.

### 3. Session / account storage

`Providers/GitLab/Session/GitLabStoredSession.swift` — fields:
`host: GitLabHost`, `user: GitLabUserSummary`,
`oauthApplicationID: String?`,
`personalAccessTokenMetadata: GitLabPersonalAccessTokenMetadata?`,
`credential: GitLabCredential`. **No `providerID` field exists**;

- Adding it as a required decode key breaks restore: old Keychain
  JSON fails DecodingError → `KeychainGitLabCredentialStore.loadSession`
  maps decode failures to `.corruptData` (KeychainGitLabCredentialStore.swift:128–143)
  → `AppSession.restore` sets `state = .failed` — a silent sign-out
  for existing users. **Must be `decodeIfPresent` with a
  "gitlab" default** (both in CodingKeys decode and the validating init).
- Keychain: `KeychainGitLabCredentialStore`, service
  `"com.low-skilled-developers.git-mobile.accounts"`, account keys are
  `"account-" + SHA256("siteURL\nuserID")` where the identity is
  `GitLabAccountID {host, userID}` (GitLabAccount.swift:37).
  No access group set; `WhenUnlockedThisDeviceOnly`, non-synced.
  GitHub accounts with the same host+userID shape would need a
  provider-mixed identity before this key scheme collides — spike
  must mix provider into the storage identity or namespace the index.
- Account index is **UserDefaults**, key `gitLabAccountIndex`
  (GitLabAccountIndexStore.swift:20), `GitLabAccountIndex`
  formatVersion 1 — contains `GitLabAccountSummary {GitLabAccountID,
  user, credentialKind, apiAccess}`, all GitLab-typed.
- What `GitLabProvider` actually needs from the session:
  `GitLabAccountID(session:)` (host + user.id), `session.host`,
  `session.credential.authorization`, `session.apiAccess`, plus
  AppSession-owned `credentialStore`/caches/`synchronizeRefreshedSession`.

### 4. Sign-in branch point

Both sign-in flows are hard-typed to `GitLabStoredSession`:

- PAT: `PersonalAccessTokenSignInModel` calls
  `authenticator.authenticate(instanceURL:token:)` returning
  `GitLabStoredSession`, then `appSession.establish(session)`
  (Features/Authentication/PersonalAccessTokenSignInModel.swift:108–128).
- OAuth: same shape via `GitLabOAuthSignInModel` (:138–157).
- The single branch point a second provider can use:
  `AppSession.establish(sessionGitLabStoredSession)`
  (Session/AppSession.swift:217–263) plus the authenticator return
  type. No `providerID` seam anywhere yet — the spike adds it to the
  session, tolerant-decoded, and branches the composition root on it.

### 5. Spike consequence (summary)

For the read-only horizon the GitHub provider must construct
GitLab-namespace infra types (error enum, cache behavior, page
wrappers, source document) rather than neutral ones. That is the
 spike's main finding: the seam exists at the composition root and
for 3 verticals' model types, but every protocol signature still
speaks GitLab; full provider split requires the Phase B/C error +
pagination neutralization, which is follow-up work (see Q1/Q2).

## Spike implementation findings (steps 1–6 done)

The spike was implemented and compiles; findings below extend the
research above with what the construction itself surfaced.

### Implementation map (all in GitMobile/Providers/GitHub/ unless noted)

- **Client layer**: `GitHubRESTClient<Transport>` (generic over
  `GitLabHTTPTransport` — `any` existential cannot conform in Swift 6),
  Link-header pagination, `GitHubRESTRequest`, PAT `Bearer` auth.
- **Wire models**: repo/branch/tag/tree/entry/commit(+files[].patch —
  commit diff is "free" on GitHub, unlike GitLab's separate endpoint).
- **Adapters** (`GitHubAdapters.swift`): `GitHubProjectLoaderAdapter`,
  `GitHubCommitLoaderAdapter`, `GitHubRepositoryLoaderAdapter` — host
  the three read-only pillars. Path resolution: API v3 has no
  id-addressable repo endpoint, so an `OSAllocatedUnfairLock` resolver
  remembers `repoID → full_name` from list payloads and derives
  owner/path from `projectWebURL` for cold sessions (`enum
  GitHubRepositoryPath`).
- **Provider** (`GitHubProvider.swift`): generic `SessionProviders`
  assembled from 3 real adapters + ~25 `GitHubUnavailable*` stubs
  (each throws or reports "unavailable"); `GitLabMarkdownRenderer`/
  `GitLabDiffRenderer` reused as provider-neutral transformers.
- **Composition root**: `GitLabStoredSession.providerID`
  (tolerant-decoded, default `"gitlab"` — old Keychain JSON keeps
  restoring), provider picker in `PersonalAccessTokenSignInView`,
  `SignedInShellView.makeProvider` branches on it.

### New findings from implementation

1. **Swift 6 strict-concurrency gotchas that cost real time**:
   `any` existential can't satisfy a protocol constraint; generic
   structs can't hold `static let`; unqualified static members of a
   generic type don't infer the parameter (hence top-level `enum
   GitHubRepositoryPath`); nested type declarations inside generic
   functions are forbidden; `NSLock.lock()` is unavailable in async —
   use `OSAllocatedUnfairLock.state.withLock` (import os).
2. **Session storage shim**: GitHub sessions ride the
   `GitLabStoredSession` container (`providerID: "github"`, PAT
   credential, GitLab-host-shaped URL) via
   `GitHubStoredSession.spikeGitLabStoredSession()` / `.spikeInit(from:)`.
   `GitLabAccountSummary.credentialKind == .personalAccessToken` keeps
   the account index honest; `apiAccess` answers `.readWrite` (PAT
   default) although GitHub write paths are all stubbed — harmless
   for read-only but a lie to display when real phases land.
3. **Compiler crash (SILBuilder `createInitExistentialRef` assertion)
   triggered by `catch let error as GitHubRESTClientError` around
   typed-throws calls** ("'as' test is always true" warning then
   assertion crash in debug builds). Fix: bare `catch { throw
   .github(error) }` for pure client calls — Swift 6 infers the exact
   error type from typed throws — and a `mapGitHubAPIError(any Error)`
   helper where JSON decoding mixes into the do-block. Reproduced on
   Xcode 27.2; worth a LESSONS_LEARNED entry.
4. **Error surface**: GitHub failures land in
   `GitLabAPIError.github(GitHubRESTClientError)` (added a nested
   case at GitLabAPIError); the 13-case API error enum eats GitHub
   statuses comfortably, as predicted in Seam finding 2.
5. **Sign-in duality**: `PersonalAccessTokenSignInModel` now owns two
   typed authenticators (GitLab + GitHub) instead of an erased
   one — the generic-erasure seam is Phase C work. GitHub PAT setup
   URL points to fine-grained/new token page; scope hint mentions
   `repo` / Contents: read.

## Decisions log

- 2026-11-16: spike reads only; Star/Clone taps avoided in simulator
  (real account).
- 2026-11-16: lazy non-recursive tree for the file browser
  (`truncated` risk of recursive=1).
- 2026-11-16: blame hidden for GitHub (no API); diff deferred to
  Phase B inc.3 scope; Actions out of scope.
- 2026-11-16: GitHub sessions ride the GitLab session container with
  `providerID: "github"` instead of a parallel keychain namespace —
  smallest reversible change for the spike; real split is Phase C.
- 2026-11-16: commit diff ships in the spike (files[].patch) even
  though not in the original v1 scope — it fell out of the commit
  adapter for free.
- 2026-11-17: sign-in landing redesigned (user decision): provider
  pills with logos (GitLab / GitHub) + a collapsed "Other ways to sign
  in" disclosure for self-managed/PAT. GitHub carries no web sign-in
  yet — its pill opens the PAT sheet with GitHub preselected
  (`PersonalAccessTokenSignInScene(provider:)`); the in-sheet provider
  segment is gone, the sheet is provider-scoped. Real GitHub OAuth is
  filed as LSD-772 and the pill will switch to it when that lands.
