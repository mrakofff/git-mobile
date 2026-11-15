# Provider abstraction plan

## Goal

Git Mobile targets GitLab today; a GitHub provider may be added later.
The app name ("Git Mobile") is already provider-neutral — the code
follows in phases, one release each.

## Phase A (done): provider seam at the composition root

- `Glab/Core/Providers/GitProvider.swift` defines `ProviderManifest`,
  `SessionProviders` (the session-scoped set of existing loading /
  serving / rendering protocols) and the `GitProvider` protocol.
- `Glab/Core/Providers/GitLabProvider.swift` owns the whole assembly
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

## Phase C: provider-neutral auth and accounts

`GitLabStoredSession`/`GitLabCredential`/`GitLabHost` become provider
session/credential/host concepts; `GitLabOAuthAuthenticating` and
`PersonalAccessTokenAuthenticating` gain provider-scoped equivalents.
`ProviderManifest.id` keys account storage.
