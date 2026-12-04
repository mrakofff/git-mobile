# Release pipeline (fastlane, CI signing)

All release logic lives in this folder; CI only calls one lane on a
macOS runner. The pipeline is CI-platform-neutral: it works anywhere a
macOS shell can run `bundle exec fastlane <lane>` (GitHub Actions today,
GitLab/Bitbucket runners by moving the call — see "Other CI platforms").

Lanes:

| Lane | What it does |
| --- | --- |
| `beta` | install CI signing (or keep local automatic) → archive → export (`app-store-connect`) → upload to TestFlight |
| `release` | same, then submits the TestFlight build to App Store review |
| `bump [type:patch]` | bumps build (and marketing) version in `project.pbxproj` |
| `release_copy [type:patch]` | `bump` + CHANGELOG entry + release commit |

## Signing model

No certificate storage (no match): the Apple Distribution certificate
(`.p12` + password) and the two App Store provisioning profiles (app +
widgets) arrive **base64-encoded in CI secrets**. On CI the lane builds a
throwaway keychain, imports the certificate, installs the profiles
(`~/Library/MobileDevice/Provisioning Profiles`, file name = profile
UUID) and switches the two shipped targets to manual signing — xcodebuild
never contacts the Developer Portal and no `-allowProvisioningUpdates`
runs there. Locally none of that happens: your ordinary keychain and
Xcode's automatic signing are used as before.

## Environment

No secret is ever committed to this public repo — everything comes from
the environment (or from files outside the repo on a dev machine). The
lanes refuse credentials that sit inside the repository.

### App Store Connect API key

| Variable | Meaning |
| --- | --- |
| `ASC_KEY_ID` | Key ID (see [ASC API keys](https://appstoreconnect.apple.com/access/integrations/api)) |
| `ASC_ISSUER_ID` | Issuer ID (top of the API keys page) |
| `ASC_KEY_CONTENT` | The `.p8` key, **base64-encoded** |

Local fallback instead of the three variables: a config file with
`{"key_id": ..., "issuer_id": ...}` plus the matching
`AuthKey_<key_id>.p8`:

```text
~/.appstoreconnect/api_key.json
~/.appstoreconnect/asc/AuthKey_<key_id>.p8        (or the legacy private_keys/)
```

Override the config location with `ASC_API_KEY_PATH` (another account).
Encode a key for CI with `base64 -i AuthKey_<key_id>.p8 | pbcopy`.

### Code signing (CI only)

| Variable | Meaning |
| --- | --- |
| `IOS_DIST_CERT_P12_BASE64` | Apple Distribution certificate, `.p12` **base64** |
| `IOS_DIST_CERT_PASSWORD` | The `.p12` export password |
| `IOS_PROFILE_APP_BASE64` | App Store profile for `com.low-skilled-developers.git-mobile`, base64 |
| `IOS_PROFILE_WIDGETS_BASE64` | App Store profile for `…git-mobile.widgets`, base64 |

Either all four are set (manual CI signing) or none (local automatic
signing). Encode a file: `base64 -i <file> | pbcopy`. The lane reads the
bundle id out of each profile and fails if a profile belongs to another
app, so the two profile secrets can't be swapped silently.

Profiles/certificates follow the Apple year cycle: rotate them in
[Identifiers/Profiles](https://developer.apple.com/account/resources/identifiers/list)
/ [Certificates](https://developer.apple.com/account/resources/certificates/list)
before they expire and update the four secrets.

### Build secrets (Configuration/Secrets.xcconfig)

`beta`/`release` archive the `GitMobile` scheme, which reads
Configuration/Secrets.xcconfig (git-ignored, included via
[Shared.xcconfig](../Configuration/Shared.xcconfig)). CI writes it from
repository secrets before building; the variable names are in
[Secrets.xcconfig.example](../Configuration/Secrets.xcconfig.example):

`GITLAB_COM_OAUTH_APPLICATION_ID`, `GITHUB_COM_OAUTH_CLIENT_ID`,
`GITHUB_COM_OAUTH_CLIENT_SECRET`, `SUBSCRIPTION_PRODUCT_ID`,
`GITMOBILE_RELAY_BASE_URL`. (`BITBUCKET_API_TOKEN` in the example is
dev-only — never referenced by a shipped build, not needed on CI.)

## Run locally

```sh
bundle install
bundle exec fastlane bump               # build number +1 (type:patch|minor|major also version)
bundle exec fastlane beta               # archive, export, upload to TestFlight
```

Local runs use your keychain + automatic signing (profiles may be
regenerated with `-allowProvisioningUpdates -authenticationKey*` from
`~/.appstoreconnect` — that is the f634164 fallback). First-time
one-off setup (Apple account, App IDs, ASC key, .p12/profiles) is
described in [docs/TESTFLIGHT.md](../docs/TESTFLIGHT.md).

## Run on CI

[.github/workflows/release.yml](../.github/workflows/release.yml)
triggers on pushing a `v*` tag. It verifies the tag points at main,
checks out, writes `Configuration/Secrets.xcconfig` from repository
secrets and calls `fastlane beta`, inside the
**`release` environment** (owner sets protection rules on it:
[repository settings](https://github.com/mrakofff/git-mobile/settings/environments)).

The runner is today a **self-hosted Mac**: GitHub-hosted macOS runners
are unavailable without a billing plan (tag runs queued out at
"capacity constraints on macOS arm64"). The runner is set up from this
repo by [ci/runner/setup.sh](../ci/runner/setup.sh) — see
[ci/runner/README.md](../ci/runner/README.md). Falling back to
GitHub-hosted: change `runs-on` back to `macos-15` once a billing plan
exists — nothing else in this pipeline depends on the runner being
self-hosted.

Repository secrets to set
([environment secrets page](https://github.com/mrakofff/git-mobile/settings/environments)
→ the `release` environment, "Add environment secret"; repo-level
[secrets](https://github.com/mrakofff/git-mobile/settings/secrets/actions)
also work):
`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_CONTENT`,
`IOS_DIST_CERT_P12_BASE64`, `IOS_DIST_CERT_PASSWORD`,
`IOS_PROFILE_APP_BASE64`, `IOS_PROFILE_WIDGETS_BASE64`, plus the
`Secrets.xcconfig` values above.

The build number is taken from TestFlight (`latest + 1`) on every CI
run, so tag builds never collide with locally bumped versions and no
bump commit is needed on the release path.

## Release flow: tag → TestFlight

1. Land changes on main.
2. If the marketing version should change: `bundle exec fastlane
   release_copy type:patch`, review the commit, push.
3. Tag and push the tag: `git tag v1.2.3 && git push origin v1.2.3`.
   That is the whole release from anywhere (iPad, another Mac, phone
   browser) — the self-hosted runner builds and uploads.
4. CI archives and uploads the build; TestFlight processes it
   (5–30 min).
5. `release` (App Store review) runs manually where you control CI, or
   locally: `bundle exec fastlane release`.

## Release notes

The TestFlight "What to Test" text is the first line of
`fastlane/release_notes/<version>.md`, or
"Bug fixes and improvements." when the file is absent.

## Secret rotation

- **ASC key**: create a new key in
  [ASC → Integrations → API keys](https://appstoreconnect.apple.com/access/integrations/api),
  base64 the `.p8` (`base64 -i AuthKey_<id>.p8 | pbcopy`), update the
  three CI secrets; keep the local files in step. Revoke the old key
  only after a successful release run.
- **Distribution certificate + profiles**: they expire with the Apple
  year. Create the certificate in
  [Certificates](https://developer.apple.com/account/resources/certificates/list),
  export the `.p12` from Keychain Access with a password, regenerate both
  profiles in
  [Profiles](https://developer.apple.com/account/resources/profiles/list),
  re-encode all three (`base64 -i … | pbcopy`) and update the four
  signing secrets.
- **`Secrets.xcconfig` values**: update in place; a rebuild picks them
  up at archive time.

## Other CI platforms (GitLab, Bitbucket)

Nothing in `fastlane/` is GitHub-specific. The whole port is: a macOS
runner that checks out the tag, writes `Configuration/Secrets.xcconfig`
and fills the same env names (`ASC_*`, `IOS_DIST_*`, `IOS_PROFILE_*`,
xcconfig values), then runs

```sh
bundle install
bundle exec fastlane beta
```

Secure the trigger the same way (only the main branch's tags, no fork
runs — the secrets must not reach fork code).

----
Part of this README is auto-generated (lane docs); the pipeline sections
are hand-written.
