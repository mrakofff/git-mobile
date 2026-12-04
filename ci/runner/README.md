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
fork must never reach this runner. That is guaranteed by the workflow
trigger — [release.yml](../../.github/workflows/release.yml) runs
**only** on a `v*` tag on this repo (`push: tags: v*`), never on
`pull_request` or fork activity, and the job sits in the protected
`release` environment that only the owner can approve. If the workflow
ever grows another trigger, stop and reconsider the self-hosted runner.
The signing and build secrets never live on the runner machine; they
are injected per-job by GitHub.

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
