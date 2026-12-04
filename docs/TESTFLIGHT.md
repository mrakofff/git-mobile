# TestFlight: setup, testing and publishing

Last updated: 2026-12-04

How a Git Mobile build gets from this repo to testers' phones, so none of
it has to be rediscovered. Part 1 is done once per developer account and
per signing storage, part 2 on every release.

| Fact | Value |
| --- | --- |
| Team ID | `TLTJ8262D5` |
| App bundle ID | `com.low-skilled-developers.git-mobile` |
| Widget extension | `com.low-skilled-developers.git-mobile.widgets` |
| App Group | `group.com.low-skilled-developers.git-mobile` |
| Signing | Manual on CI from secrets: `.p12` + 2 profiles base64 → throwaway keychain ([fastlane/Fastfile](../fastlane/Fastfile)); automatic locally |
| Lane | `bundle exec fastlane beta` — CI calls it from a `v*` tag ([.github/workflows/release.yml](../.github/workflows/release.yml)) |
| CI runner | **Self-hosted Mac** ([ci/runner/](../ci/runner/)) — GitHub-hosted `macos-15` is the fallback once a billing plan exists |
| Credentials | Environment on CI; files outside the repo (`~/.appstoreconnect/`) locally |

The repo is public: **no key, token or `Secrets.xcconfig` is ever
committed.** The lanes refuse an API-key config that sits inside the
repo.

## 1. One-time setup

### 1.1 Apple Developer account

1. Membership active, you are Account Holder/Admin —
   [developer.apple.com/account](https://developer.apple.com/account).
2. **Identifiers** → App IDs for the app and the widgets extension
   ([Identifiers](https://developer.apple.com/account/resources/identifiers/list)).
   Both need the **App Groups** capability with the group above. The app
   ID also needs **Push Notifications** (Live Activity push through the
   update relay). After a capability change, regenerate the profile and
   refresh the CI secret (part 1.3.1); local signing regenerates
   profiles itself.
3. The app's entitlements are in
   [Configuration/GitMobileApp.entitlements](../Configuration/GitMobileApp.entitlements)
   (App Group + `aps-environment`). The widget and tests use
   `Configuration/GitMobile.entitlements` (App Group only).

### 1.2 App record in App Store Connect

[App Store Connect → Apps](https://appstoreconnect.apple.com/apps) →
**+ New App**: platform iOS, bundle ID above, SKU any unique string. An
upload is rejected until the record exists. Fill in the compliance
answers once; `ITSAppUsesNonExemptEncryption` is `false` in
[Info.plist](../Configuration/GitMobile-Info.plist), so no export
compliance prompt appears per build.

### 1.3 App Store Connect API key (what fastlane signs in with)

1. [Users and Access → Integrations → App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api)
   → generate a key with the **App Manager** (or Admin) role. This is a
   different key from the APNs key in part 3.
2. Download `AuthKey_<key_id>.p8` — **Apple allows the download only
   once.** Keep a copy in a password manager.
3. Put the files here (not in the repo):

   ```text
   ~/.appstoreconnect/api_key.json                     {"key_id": "...", "issuer_id": "..."}
   ~/.appstoreconnect/asc/AuthKey_<key_id>.p8          (or the legacy private_keys/)
   ```

   On this machine the keys are `~/.appstoreconnect/asc/` (CI key
   B48YG5X73D, local fastlane key KA49ZXNTVB); a README there maps
   every file to its secret.

   `issuer_id` is shown at the top of the API keys page. On CI the same
   key is passed as `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_CONTENT`
   (base64 of the `.p8`); locally the file fallback above is used.
   Another account: `ASC_API_KEY_PATH=/path/to/api_key.json bundle exec
   fastlane beta` (the `.p8` must still sit in
   `~/.appstoreconnect/asc/`).

Docs: [app_store_connect_api_key](https://docs.fastlane.tools/actions/app_store_connect_api_key/),
[Creating API keys](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api).

### 1.3.1 Distribution certificate and profiles (code signing)

No certificate storage: the signing material travels through CI secrets
in base64 ([fastlane/README.md](../fastlane/README.md) has the full
name list):

1. Create (or reuse) an **Apple Distribution** certificate:
   [Certificates](https://developer.apple.com/account/resources/certificates/list)
   → + → Apple Distribution; download the `.cer`, double-click to install,
   then in Keychain Access export the **private key together with the
   certificate as a `.p12`** and set an export password.
2. Create two **App Store** provisioning profiles for
   `com.low-skilled-developers.git-mobile` and
   `com.low-skilled-developers.git-mobile.widgets`:
   [Profiles](https://developer.apple.com/account/resources/profiles/list)
   → + → App Store → pick the App ID → pick the certificate → download.
3. Encode everything for the secrets:

   ```sh
   base64 -i dist.p12 | pbcopy           # → IOS_DIST_CERT_P12_BASE64
   # the export password → IOS_DIST_CERT_PASSWORD
   base64 -i app.mobileprovision | pbcopy    # → IOS_PROFILE_APP_BASE64
   base64 -i widgets.mobileprovision | pbcopy # → IOS_PROFILE_WIDGETS_BASE64
   ```

4. Put the four values into the CI secrets, environment `release`
   ([environments](https://github.com/mrakofff/git-mobile/settings/environments)).

   On this machine the files live in `~/.appstoreconnect/certs/`
   (`distribution.p12` uses the password from the password manager); a
   README there maps every file to its secret.

On CI these are installed into a throwaway keychain and the profiles
directory; the build signs manually. Profiles live one year — rotate
before expiry (see the rotation section in
[fastlane/README.md](../fastlane/README.md)).

### 1.4 Local tooling

```sh
xcode-select --install          # command line tools
brew install ruby               # the macOS system Ruby is too old
bundle install                  # Gemfile pins fastlane ~> 2.227
```

### 1.5 Local build configuration

```sh
cp Configuration/Secrets.xcconfig.example Configuration/Secrets.xcconfig
```

Fill in the values you have; empty ones degrade gracefully (see the file
comments). It is git-ignored and **not copied into new worktrees — copy it
by hand.** For a TestFlight build you need at least
`GITLAB_COM_OAUTH_APPLICATION_ID` and `GITHUB_COM_OAUTH_CLIENT_ID`, and
`GITMOBILE_RELAY_BASE_URL` if the build should use the update relay (see
part 3). Values are read at **archive time**: a build made without them
ships without them.

## 2. Every release

The tag path (CI): **tag → TestFlight**. `.github/workflows/release.yml`
runs on a `v*` tag push to main, writes `Configuration/Secrets.xcconfig`
from repository secrets and calls `fastlane beta` on the **self-hosted
runner** — a Mac set up once by
[ci/runner/setup.sh](../ci/runner/setup.sh) (see
[ci/runner/README.md](../ci/runner/README.md): requirements, service
mode, token, removal). The build number is taken from TestFlight
(`latest + 1`) — **no bump commit is needed**:

```sh
git tag v1.2.3 && git push origin v1.2.3   # → CI builds and uploads
```

That is the whole release from **anywhere**: push the tag from an
iPad, another Mac or a phone browser (anything signed into GitHub) —
the runner Mac does the build. It only has to be awake and on the
network at that moment (keep it plugged in, `caffeinate -dis` during
the run, or install the runner as a service). No signing secrets live
on the runner: the job brings them from the `release` environment.

GitHub-hosted (`macos-15`) remains the fallback — it needs a billing
plan on the account; without it tag runs queue out at "capacity
constraints on macOS arm64". Switching back is a one-line `runs-on`
change in the workflow.

The local path (when CI is not available):

```sh
bundle exec fastlane bump               # build number +1
bundle exec fastlane bump type:patch    # also patch|minor|major
bundle exec fastlane release_copy       # bump + CHANGELOG.md + version commit
bundle exec fastlane beta               # archive, export, upload to TestFlight
```

- **Build numbers must strictly increase** per version
  (`CURRENT_PROJECT_VERSION`); App Store Connect rejects a repeat. On CI
  the number comes from TestFlight, so tag builds cannot collide; locally
  bump before every upload, even after a failed one that got through.
- `beta` installs the signing secrets on CI (or uses the local keychain),
  archives the `GitMobile` scheme (Release), exports with the
  `app-store-connect` method into `build/` (git-ignored), reuses
  `.deriveddata/`, then uploads with the API key. The TestFlight
  "What to Test" text is the first line of
  `fastlane/release_notes/<version>.md`, or
  "Bug fixes and improvements." when the file is absent.
- **App Store review**: `bundle exec fastlane release` on a machine with
  credentials submits the latest TestFlight build for review (store
  listing is managed in App Store Connect).
- After the upload App Store Connect **processes** the build (usually
  5–30 minutes). The build shows under
  [TestFlight](https://appstoreconnect.apple.com/apps) → iOS Builds; you get
  an email when it is ready.
- Commit the version bump (`release_copy` does) and push **only when you
  decide to**.

Docs: [upload_to_testflight](https://docs.fastlane.tools/actions/upload_to_testflight/),
[fastlane/README.md](../fastlane/README.md) (env names, rotation, other
CI platforms).

## 3. Update relay and Live Activity push (when a build uses it)

The relay (`relay/`, see [relay/README.md](../relay/README.md) and
[relay/CONTRACT.md](../relay/CONTRACT.md)) keeps Live Activities fresh in
the background. A build talks to it only if `GITMOBILE_RELAY_BASE_URL` was
set when it was archived.

How it works: when the app starts tracking a pipeline it registers the
activity with the relay and, with the app's **own** Git token, creates a
webhook on the project (GitLab `pipeline_events`; GitHub `workflow_run` +
`workflow_job`) pointing at the relay. The Git host posts pipeline events to
the relay, which turns them into the Live Activity state and sends APNs. The
webhook is removed when the project has no tracked pipelines left.

- **Relay deployment** (Railway, variables with their sources, smoke checks,
  rollback): [relay/README.md, "Railway setup"](../relay/README.md#railway-setup).
- **Relay environment** (see `relay/.env.example`): `DATABASE_URL`,
  `HOOK_SECRET` (>= 32 random characters; per-install webhook tokens are
  derived from it, so rotating it invalidates all existing webhooks),
  `PUBLIC_BASE_URL` (the public origin put into the hook URLs), the three
  `APNS_*` values, optional `PORT`. There is no `ENCRYPTION_KEY` anymore.
- **Webhooks need rights.** GitLab: Maintainer or Owner on the project (the
  account token needs the `api` scope / OAuth). GitHub: admin access to the
  repository. Without them (403/404) or on an unreachable host the app
  stays silent and the activity just keeps updating while the app runs, as
  without the relay. Webhooks can also be switched off by GitLab after
  repeated delivery failures.
- **Sandbox vs production tokens.** A build run from Xcode (Debug) gets
  *sandbox* push tokens; TestFlight and App Store builds get *production*
  ones. The app sends which one it is, and a mismatch shows up on the relay
  as `BadDeviceToken`/410 and silently drops the activity. Test background
  updates with a **TestFlight build**, not only with a Debug run.
- **Push-to-start** (iOS 17.2+ only, older installs never use it): while the
  app runs it also registers the device's APNs push-to-start token with the
  relay plus the standing subscriptions ("all pipelines of project X on
  branch Y"). When a webhook then announces a pipeline **nobody tracks
  yet**, the relay can start a Lock Screen card by itself (`event: start`)
  — without the app opening. The push-to-start token and the subscription
  list are stored on the relay, carry no Git secrets (same Privacy list as
  below, see also [PRIVACY.md](../PRIVACY.md)), and are dropped on
  unregister, on a dead token or after 7 days. Contract details:
  [relay/CONTRACT.md](../relay/CONTRACT.md), the "Push-to-start (v3)"
  section; a TestFlight device check: subscribe to a project, background
  the app, start a fresh pipeline and confirm the card appears.
- **Privacy.** Git host tokens never leave the device: the relay does not
  receive, store or use them (it does not call GitLab/GitHub at all). It
  stores: the random install id and the hash of the install secret, the
  Live Activity push token, the provider + target ids (project and pipeline /
  repo and run id), the activity's static attributes (project path, branch,
  pipeline number, URL), and, for GitHub runs, the public job states
  (name, status) it accumulates. Rows are deleted at the final update, on a
  dead push token, on unregister, or after 24 h. It also sees the webhook
  payloads the Git host sends (public pipeline/job metadata). The "does not
  operate a server" statements in [PRIVACY.md](../PRIVACY.md) and the App
  Privacy answers in App Store Connect still have to be **checked against
  this list** before a build with a relay URL is distributed (not edited
  here).

## 4. Testing a build

1. **Internal testers** (up to 100 people from your App Store Connect
   team): [Users and Access](https://appstoreconnect.apple.com/access/users)
   → add the person with a role, then TestFlight → Internal Testing → add
   them to a group. No beta review; the build is installable as soon as
   it finishes processing.
2. **External testers**: TestFlight → External Testing → create a group,
   add testers by email or a public link. The first build of a version goes
   through **Beta App Review** (usually about a day); fill in the test
   information and contact once.
3. Testers install **TestFlight** from the App Store, accept the invite and
   install the build. Builds expire after 90 days.
4. Per-feature checks worth doing on a TestFlight build:
   - Sign-in on each provider; widget and Live Activity permissions.
   - Track a running pipeline, **lock the phone / background the app for
     several minutes**, and confirm the Lock Screen card and Dynamic Island
     keep updating and show the final status.
   - Stop tracking and confirm no further pushes arrive.

Docs: [TestFlight overview](https://developer.apple.com/testflight/),
[Distributing beta builds](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases),
[Invite testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-internal-testers).

## 5. Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `Missing ASC credentials: …` | Part 1.3 not done; on CI one of `ASC_KEY_ID`/`ASC_ISSUER_ID`/`ASC_KEY_CONTENT` is unset; locally `ASC_API_KEY_PATH` is wrong. |
| `Missing private key: …AuthKey_<id>.p8` | The `.p8` is not in `~/.appstoreconnect/asc/` (or the legacy `private_keys/`) or `key_id` in the json does not match its name. |
| `… is inside the repo — keep it outside` | The lane refuses repo-local credentials on purpose. |
| CI: run stuck in "Queued" forever | No self-hosted runner is online — start it (`run.sh` or `./svc.sh start` on the runner Mac; see [ci/runner/README.md](../ci/runner/README.md)). |
| CI: run fails at "Preflight" | The runner Mac lost Xcode or Ruby (macOS update, PATH change) — rerun `ci/runner/setup.sh` checks or fix `brew install ruby`. |
| CI: "Missing signing env on CI" | One of the four `IOS_DIST_CERT_*`/`IOS_PROFILE_*` secrets is unset — they are all-or-nothing. |
| CI: profile/certificate import fails | The base64 got truncated or a password changed — re-encode (`base64 -i … | pbcopy`) and update the secret (part 1.3.1). `IOS_PROFILE_APP_BASE64` and `IOS_PROFILE_WIDGETS_BASE64` swapped also fails loudly: the lane reads the bundle id from each profile. |
| Export: "no valid signing certificate matching the profile" | The profile references a revoked/expired certificate — create a fresh pair (part 1.3.1). |
| Upload fails: build number already used | Local path: run `bundle exec fastlane bump`, then `beta` again. Tag path takes the number from TestFlight — check no parallel run bumped past it. |
| Provisioning/profile error at archive (local run) | A capability changed in the portal (Push, App Groups) — rerun with `-allowProvisioningUpdates` (local `beta` does this), then regenerate the profiles for the CI secrets (part 1.3.1). |
| Build works but sign-in or relay is "not configured" | `Secrets.xcconfig` was empty/missing at archive time. In a worktree copy it from the main checkout first; on CI check the repository secrets. |
| Live Activity never updates in background on TestFlight | Relay URL missing in that build, APNs key not set on the relay, Push Notifications capability missing on the App ID (part 1.1 / 3), or the webhook could not be created (no Maintainer/admin rights on the project — check the project's Webhooks settings for a hook to the relay URL). |
| `ruby`/`bundle` errors | Use the Homebrew Ruby (`which ruby`), then `bundle install`. |
| fastlane wrote files outside the repo | It should not: analytics are off and spaceship cookies go to `fastlane/local/`. |
