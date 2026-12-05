# Self-hosted release runner

GitHub-hosted macOS runners are unavailable to this repo without a
billing plan (queued runs die at "capacity constraints on macOS arm64",
see v1.0.1). The release pipeline therefore runs on a **self-hosted
runner on your own Mac**: any Mac becomes the release machine in a few
minutes — the setup is fully scripted in this repo, nothing is done
"from memory".

How a release reaches TestFlight: `git push` a `v*` tag →
[release.yml](../../.github/workflows/release.yml) runs on this runner
→ `fastlane beta` builds, signs from repository secrets and uploads.
You can push the tag from any device signed into GitHub — an iPad, a
different Mac, a phone browser. The Mac running the runner just needs
to be awake and on the network at that moment.

## Requirements

- A Mac (arm64 or x86_64) with **Xcode** installed and licensed
  (`xcodebuild -version` works).
- **~20 GB free disk** for Xcode caches + DerivedData + the runner.
- Ruby ≥ 3.1 (Homebrew: `brew install ruby`).
- The machine must not sleep during a build. Keep it plugged in, or
  run `caffeinate -dis` while a release is in flight (or install the
  runner as a **service**, which also keeps it running with no user
  logged in).
- The machine needs network access **at build time** — nothing secret
  is installed during setup; signing keys arrive per-job from the
  repository's `release` environment.

## Setup (from zero)

1. Clone this repo, then:

   ```sh
   cd ci/runner && ./setup.sh
   ```

   The script checks Xcode and Ruby, downloads the pinned
   `actions-runner-osx-*.tar.gz` release (sha256-verified), unpacks it
   into `~/actions-runner/git-mobile-<arch>` (outside the repo on
   purpose) and registers it with labels `macOS,<arch>` — the labels
   the workflow's `runs-on: [self-hosted, macOS, ARM64]` matches on.
2. When it asks for the **registration token**: open
   https://github.com/mrakofff/git-mobile/settings/actions/runners →
   *New self-hosted runner* → copy the one-time token (valid ~1 hour).

   No-browser alternative: a **classic PAT with the `repo` scope**
   stored in a password manager also works as the token (the setup
   page needs the browser only when refreshing; a PAT does not expire
   in an hour). Never commit it anywhere.
3. Trial run: `~/actions-runner/git-mobile-<arch>/run.sh` (or rerun
   setup with `--service` for the launchd service).

`setup.sh --dry-run` downloads and sha256-verifies the archive and
prints the steps it would take, without registering anything. Other
flags: `--service` (install + start the launchd service right away),
`--dir <path>` (custom unpack directory), `--labels a,b` (extra
labels).

## Service mode vs. run.sh

| | `./run.sh` | `./svc.sh install && ./svc.sh start` |
| --- | --- | --- |
| Runs without a logged-in user | no | **yes** |
| Keeps running after logout / reboot | no | yes |
| Good for | testing a setup | the release Mac |

The service is a per-user launchd agent; manage it from the runner
directory: `./svc.sh stop | start | uninstall`.

## Isolation

The runner executes CI code on a Mac that a human also uses. Keep the
blast radius small — recommended setup, in order of impact:

1. **Dedicated non-admin user.** Create a separate user account for the
   runner (e.g. `ghrunner`) and install the runner under its home.
   Pipeline steps then run with that user's permissions, not yours: no
   access to your home directory, documents, or your login keychain.
   Do not give it admin rights — it needs none (see the caveat below).
2. **launchd *daemon*, not a user agent.** `svc.sh` installs a per-user
   LaunchAgent (`~/Library/LaunchAgents/…`), which runs as whoever is
   logged in — on a daily-driver Mac that is *you*. For real isolation
   install a system-level LaunchDaemon (`/Library/LaunchDaemons/…`)
   that runs `run.sh` as the dedicated user. The runner service
   supports this via `GITHUB_ACTIONS_RUNNER_SERVICE_TEMPLATE` (point it
   at a plist with `UserName` set to the runner user); `svc.sh` refuses
   to run as root, so `sudo launchctl bootstrap system …` loads it
   instead.
3. **Global toolchains.** Put Xcode and Homebrew Ruby in system
   locations (`/Applications`, `/opt/homebrew`) rather than under any
   user's home, so the runner user and `xcode-select` agree regardless
   of who is logged in.
4. **Ephemeral runners — trade-off, off by default.** Registering with
   `config.sh --ephemeral` deletes the runner registration after each
   job, so no stale credentials survive on disk. The cost: every single
   job needs a fresh one-time registration token (~1 h validity) —
   either minted manually or injected from a secret, plus one extra
   round trip per run. Acceptable for a dedicated build fleet; overkill
   for one Mac — hence not the default here.

`setup.sh --dedicated-user` is **not** automated — running it refuses
with the steps above (create the user, install under it, daemon plist)
printed, instead of silently reconfiguring the machine.

## Removing the runner

```sh
cd ~/actions-runner/git-mobile-<arch>
./svc.sh uninstall     # if it ran as a service
./config.sh remove --token <one-time-token>   # from the runners page
cd ~ && rm -rf git-mobile-<arch>
```

Also remove the runner from
[the runners page](https://github.com/mrakofff/git-mobile/settings/actions/runners)
if it still appears offline there.

## Security model (do not widen)

The repo is public, so self-hosted runners are dangerous: a PR from a
fork must never reach this runner. Two layers enforce that:

- [release.yml](../../.github/workflows/release.yml) runs **only** on a
  `v*` tag on this repo (`push: tags: v*`), never on `pull_request` or
  fork activity, and the job sits in the protected `release` environment
  that only the owner can approve.
- [ci.yml](../../.github/workflows/ci.yml) (the build job) also runs on
  this runner, so its `app-build` job carries an explicit guard:
  `github.event_name == 'push' || github.event.pull_request.head.repo
  .full_name == github.repository` — a PR opened from a fork is skipped
  there, not executed on the owner's Mac. Fork PRs therefore get no CI
  on this machine; that is deliberate.

If either workflow ever grows another trigger, stop and reconsider the
self-hosted runner. The signing and build secrets never live on the
runner machine; they are injected per-job by GitHub, and the release
secrets only reach jobs gated by the environment's approval rules.

## Verifying the new runner

1. On the runner Mac: the `run.sh` session prints `Listening for Jobs`,
   or the service is running (`launchctl list | grep actions.`).
2. The runner shows Idle under
   [runners](https://github.com/mrakofff/git-mobile/settings/actions/runners)
   with the labels `macOS`, `ARM64` (or `X64`).
3. Push a test tag (`git tag v0.0.0-runner-test && git push origin
   v0.0.0-runner-test`) and watch
   [Actions](https://github.com/mrakofff/git-mobile/actions) pick the
   run on the self-hosted runner; then delete the tester from
   TestFlight.

## First build on a fresh runner

The job runs `bundle install` itself: a fresh Mac installs the Ruby
gems on the first run (this takes a few minutes; later runs reuse the
bundle). Xcode version must match what the project expects — see
[docs/TESTFLIGHT.md](../../docs/TESTFLIGHT.md) for the full release
checklist and the tooling setup.
