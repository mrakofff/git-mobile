# Provider abstraction plan

## Goal

Git Mobile targets GitLab today; a GitHub provider may be added later.
The app name ("Git Mobile") is already provider-neutral — the code
follows in phases, one release each.

## Phase A (done): provider seam at the composition root

- `GitMobile/Core/Providers/GitProvider.swift` defines `ProviderManifest`,
  `SessionProviders` (the session-scoped set of existing loading /
  serving / rendering protocols) and the `GitProvider` protocol.
- `GitMobile/Core/Providers/GitLabProvider.swift` owns the whole assembly
  (session client, Live loaders, renderers) that used to be
  hand-rolled in `SignedInShellView.init`.
- A future provider implements `GitProvider` and the composition root
  picks it by account host.

Deliberately NOT done in Phase A: renaming `GitLab*` types. The wire
DTOs encode GitLab REST v4 contracts with tolerant decoding for
self-hosted variance; inventing neutral copies now would be
speculative mapping before any GitHub work exists.

## Phase B: neutral view-facing types, one vertical at a time

When actual GitHub work starts: for each vertical (projects, issues,
merge requests, todos, …) introduce a neutral view-facing type mapped
in the provider adapter from the wire DTO. Never reskin a wire struct
into a "neutral" name — the wire type stays GitLab-shaped, the adapter
maps. Capability additions (e.g. checks/CI differences) extend the
existing protocols rather than forking them.

### Increment 1 (done): neutral `Project` for the projects vertical

- `GitMobile/Core/Model/Project.swift` — neutral view-facing `Project`
  struct plus `ProjectLoading` / `ProjectResolving` /
  `ProjectStarringServing` capabilities (default methods mirror the
  wire protocols: single-page fallbacks for the first-page and
  event-carrying loaders).
- `GitMobile/Core/Providers/GitLabProjectAdapter.swift` — field-for-field
  `Project(GitLabProject)` and `GitLabProject(Project)` mappers;
  `GitLabProjectLoaderAdapter` / `GitLabProjectStarringAdapter` wrap
  the Live wire loaders.
- `SessionProviders` now exposes `projectLoader` /
  `projectStarringService` as the neutral capabilities; every projects-
  vertical consumer (models, views, issue creation, search, home,
  deep-link resolver, tests) sees only the neutral type.
- Live wire services (`LiveGitLabProjectLoader`,
  `GitLabProjectPage`, starring/status wire services) stay untouched;
  the adapters map at the composition root.
- Note: with `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, extension
  initializers on a neutral type must be marked `nonisolated` or
  they cannot be called from `@concurrent` adapter methods.

## Phase D (done): neutral file/folder structure

The repo now mirrors the provider seam on disk:

- `GitMobile/Providers/GitLab/` holds the whole GitLab wire layer — `API/`,
  `Authentication/`, `Session/`, `Cache/` (response caches + avatar
  loader), the `GitLabProvider` assembly and `GitLabProjectAdapter` —
  moved from `Core/` with file names intact (names tell the truth
  inside a GitLab folder). `GitMobileTests` mirrors the layout.
- `GitMobile/Core/` keeps only neutral layers: `Model` (`Project.swift`,
  `ProjectTaxonomy.swift`), `DesignSystem`, `Markdown`, `Syntax`,
  and `Providers/GitProvider.swift`.
- Type renames for already-neutral content: `ProjectVisibility` /
  `ProjectNamespace` / `ProjectFeatureAccessLevel` (extracted from the
  wire DTO file into Core/Model), `AppTab`, `Theme`,
  `AppearanceSetting`, `AppFooter`, and the Syntax family
  (`SyntaxHighlighter`, `SyntaxLanguage`, …, env key
  `.syntaxHighlighter`).
- Policy: `Live*` / `*Endpoints*` files inside `Features/<vertical>/`
  stay colocated until that vertical's Phase B migration — moving
  them early is churn that the vertical migration would redo.
- Deliberately untouched: asset/suffix string literals
  (`GitLabLogo`, `glab*-colors`, `.glab-download-`, cache directory
  name), the `UserDefaults` appearance key (`"GlabAppearance"` —
  renamed keys reset user settings), vendor-named icon pipeline
  (`GitLabIcons.json` / `sync-gitlab-icons.sh`), `Configuration/` +
  build settings + scheme (target renaming is a separate decision).
- Note: pbxproj uses file-system-synchronized root groups, so all of
  these moves/renames needed zero project-file changes (`git mv`
  only).

## Phase C: provider-neutral auth and accounts

`GitLabStoredSession`/`GitLabCredential`/`GitLabHost` become provider
session/credential/host concepts; `GitLabOAuthAuthenticating` and
`PersonalAccessTokenAuthenticating` gain provider-scoped equivalents.
`ProviderManifest.id` keys account storage.

## Neutral names of the shared seam (LSDGM-26)

Protocols and helper types of the seam (`SessionProviders` capabilities,
`SourceDocument`, `RepositorySourceLoadError`, `DiffFile`, `ProjectListMode`,
`APIAccess`, `AccountID`, `UserSummary`, `HTTPTransport`, markdown/avatar
loaders) carry provider-neutral names; `GitLab*` back-aliases live in
`Providers/GitLab/GitLabNeutralAliases.swift`. New code uses the neutral
names. Still GitLab-named: the wire structs that protocol signatures
return (`GitLabIssue`, `GitLabMergeRequest`, `GitLabPipeline`, …) — a
Phase B vertical each — and the session/auth containers (Phase C).
