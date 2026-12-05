#!/bin/bash
# Set up a GitHub Actions self-hosted runner for this repo on a Mac.
#
# A v* tag push runs .github/workflows/release.yml, which needs a Mac
# with Xcode. GitHub-hosted macOS runners are unavailable without a
# billing plan (LSDGM-50), so any Mac becomes the release runner in a
# few minutes: clone this repo, run this script, paste a one-time
# registration token. The runner never needs signing secrets — the
# job takes them from the repository's `release` environment.
#
# Usage:
#   ./setup.sh                  # interactive: download, unpack, register
#   ./setup.sh --dry-run        # download + checks only, print the steps
#   ./setup.sh --service        # also install/start the launchd service
#   ./setup.sh --dir <path>     # unpack into <path> (default ~/actions-runner/<name>)
#   ./setup.sh --labels a,b     # extra labels for the runner
#   ./setup.sh --dedicated-user # print the isolation setup, change nothing
#
# The registration token is one-time (valid ~1 hour) and is entered
# interactively; it is never written to this repo. See ci/runner/README.md.

set -euo pipefail

# Pinned runner version + its sha256 sums (from
# https://github.com/actions/runner/releases). Update both together.
RUNNER_VERSION="2.338.2"
SHA256_arm64="25a065af409ffa317ab4d5a3b614dd15fc9c40f2172bc1b35a1b1258e919a388"
SHA256_x64="109fff505a34014a7e8d1acb850c33d404811102f572b8fb9788e2fff013cc49"

REPO_URL="https://github.com/mrakofff/git-mobile"
REPO_NAME="git-mobile"

DRY_RUN=0
WANT_SERVICE=0
INSTALL_DIR=""
EXTRA_LABELS=""

say()  { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

usage() {
    sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'
    exit "${1:-0}"
}

# Isolation is deliberately NOT automated (LSDGM-53): it restructures
# the machine, so it prints the recipe instead of doing it. Keep the
# steps here and the README «Isolation» section in sync.
dedicated_user_instructions() {
    say ""
    say "Not automated on purpose — these steps restructure the machine:"
    say ""
    say "  1. Create a dedicated non-admin user for the runner:"
    say "       sudo sysadminctl -addUser ghrunner -fullName 'GitHub Runner' -shell /bin/bash"
    say "     Do NOT grant admin rights — the build needs none."
    say ""
    say "  2. Log in as that user (or sudo -iu ghrunner) and run this"
    say "     script from its home, so the runner unpacks and registers"
    say "     under its own account — not yours:"
    say "       ./setup.sh --service"
    say ""
    say "  3. For a true daemon instead of a per-user LaunchAgent,"
    say "     install a system LaunchDaemon that runs run.sh as the"
    say "     dedicated user (svc.sh is per-user by design):"
    say "       - copy bin/actions.runner.plist.template to"
    say "         /Library/LaunchDaemons/, set UserName to the runner"
    say "         user in the plist;"
    say "       - point the runner at it with"
    say "         GITHUB_ACTIONS_RUNNER_SERVICE_TEMPLATE before svc.sh;"
    say "       - load it:  sudo launchctl bootstrap system <plist>"
    say ""
    say "  4. Keep Xcode (/Applications) and Homebrew Ruby"
    say "     (/opt/homebrew) in global locations — no per-user homes."
    say ""
    say "  Ephemeral (--ephemeral in config.sh): re-registers after"
    say "  every job, needs a fresh token per run — trade-off and why"
    say "  it is off by default: ci/runner/README.md «Isolation»."
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run)  DRY_RUN=1 ;;
        --service)  WANT_SERVICE=1 ;;
        --dir)      INSTALL_DIR="${2:?--dir needs a path}"; shift ;;
        --labels)   EXTRA_LABELS="${2:?--labels needs a value}"; shift ;;
        --dedicated-user) dedicated_user_instructions ;;
        -h|--help)  usage 0 ;;
        *)          echo "Unknown option: $1" >&2; usage 1 ;;
    esac
    shift
done

# --- preflight: what the release job needs on the machine -------------

ARCH="$(uname -m)"
case "$ARCH" in
    arm64)  SHA256="$SHA256_arm64"; ASSET="actions-runner-osx-arm64-${RUNNER_VERSION}.tar.gz"; LABEL_ARCH="ARM64" ;;
    x86_64)
        warn "x86_64 Mac: supported, but the workflow only picks this runner up if its label list includes X64 (runs-on is [self-hosted, macOS, ARM64])."
        SHA256="$SHA256_x64"; ASSET="actions-runner-osx-x64-${RUNNER_VERSION}.tar.gz"; LABEL_ARCH="X64"
        ;;
    *) die "unsupported architecture: $ARCH (need arm64 or x86_64)" ;;
esac

if [ -z "$INSTALL_DIR" ]; then
    INSTALL_DIR="$HOME/actions-runner/${REPO_NAME}-${ARCH}"
fi

say "Runner ${REPO_URL} — setup"
say "  machine:   $(sw_vers -productVersion 2>/dev/null || echo macOS) ($ARCH)"
say "  version:   ${RUNNER_VERSION} ($ASSET)"
say "  directory: ${INSTALL_DIR}"
say ""

: "${XCODE_PATH:=$(xcode-select -p 2>/dev/null || true)}"
[ -n "$XCODE_PATH" ] || die "xcode-select -p found no developer directory. Install Xcode and run: sudo xcode-select -s /Applications/Xcode.app"
xcodebuild -version >/dev/null 2>&1 || die "xcodebuild does not run (path: ${XCODE_PATH}). Open Xcode once and accept the license, or check xcode-select."
say "ok: Xcode $(xcodebuild -version 2>/dev/null | sed -n '1s/^Xcode //p') at ${XCODE_PATH}"

# The job needs Ruby >= 3.1 for fastlane (the macOS system Ruby is too old).
if ! command -v ruby >/dev/null 2>&1; then
    BREW_PREFIX="$(command -v brew >/dev/null 2>&1 && brew --prefix || echo /opt/homebrew)"
    die "no ruby in PATH. Install Homebrew Ruby: brew install ruby AND add \"${BREW_PREFIX}/opt/ruby/bin\" to PATH."
fi
RUBY_MAJOR_MINOR="$(ruby -e 'printf "%d.%d", *RUBY_VERSION.split(".")[0, 2].map(&:to_i)' 2>/dev/null || true)"
[ -n "$RUBY_MAJOR_MINOR" ] || die "ruby does not run: $(ruby -v 2>&1 | head -1)"
case "$RUBY_MAJOR_MINOR" in
    3.1|3.2|3.3|3.4|4.0|4.1|4.2|4.3) ;;
    *)
        BREW_PREFIX="$(command -v brew >/dev/null 2>&1 && brew --prefix || echo /opt/homebrew)"
        die "ruby ${RUBY_MAJOR_MINOR} is too old — fastlane needs >= 3.1. Run: brew install ruby and put \"${BREW_PREFIX}/opt/ruby/bin\" first in PATH."
        ;;
esac
say "ok: ruby $(ruby -v | awk '{print $2}')"
say ""

# --- download + verify the runner archive ------------------------------

DOWNLOAD_DIR="$(mktemp -d /tmp/gitmobile-runner.XXXXXX)"
trap 'rm -rf "$DOWNLOAD_DIR"' EXIT
ARCHIVE_PATH="${DOWNLOAD_DIR}/${ASSET}"
URL="https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/${ASSET}"

if [ -x "${INSTALL_DIR}/config.sh" ]; then
    warn "${INSTALL_DIR} already contains a configured runner; delete it first (config.sh remove, then rm -rf) or pass --dir."
fi

say "Downloading ${URL}"
curl -fSL --retry 3 -o "$ARCHIVE_PATH" "$URL" || die "download failed: ${URL}"
echo "${SHA256}  ${ARCHIVE_PATH}" | shasum -a 256 -c - >/dev/null \
    || die "sha256 mismatch for ${ASSET} — expected ${SHA256}. Check ci/runner/setup.sh against the release page."
say "ok: sha256 verified (${SHA256})"
say ""

STEPS="$(cat <<EOS
Steps this script would take next (skipped by --dry-run):
  1. mkdir -p '${INSTALL_DIR}' && tar -xzf '${ARCHIVE_PATH}' -C '${INSTALL_DIR}'
  2. cd '${INSTALL_DIR}' && ./config.sh --url ${REPO_URL} --token <one-time-token> --labels macOS,${LABEL_ARCH}${EXTRA_LABELS:+,${EXTRA_LABELS}}
     (get the token: ${REPO_URL}/settings/actions/runners → New self-hosted runner;
      a repo-scoped classic PAT also works non-interactively; never commit it)
  3. run the job to test: push a v* tag, watch ${REPO_URL}/actions
EOS
)"

if [ "$DRY_RUN" = 1 ]; then
    say "$STEPS"
    if [ "$WANT_SERVICE" = 1 ]; then
        say "  4. ./svc.sh install && ./svc.sh start   # launchd service, survives logout"
    fi
    say ""
    say "Dry run complete: archive downloaded to ${ARCHIVE_PATH} (kept until exit)."
    exit 0
fi

# --- unpack, register, (optionally) install as a service ---------------

mkdir -p "$INSTALL_DIR"
tar -xzf "$ARCHIVE_PATH" -C "$INSTALL_DIR"
say "Unpacked into ${INSTALL_DIR}"

say ""
say "A registration token is required: one-time, ~1 hour, from"
say "  ${REPO_URL}/settings/actions/runners → 'New self-hosted runner'"
say "(or use a repo-scoped classic PAT stored in a password manager)."
printf 'Registration token: '
read -r RUNNER_TOKEN
[ -n "$RUNNER_TOKEN" ] || die "empty token — nothing to register with."

LABELS="macOS,${LABEL_ARCH}${EXTRA_LABELS:+,$EXTRA_LABELS}"
cd "$INSTALL_DIR"
./config.sh --url "$REPO_URL" --token "$RUNNER_TOKEN" --labels "$LABELS" --unattended

say ""
say "Runner registered with labels: ${LABELS}"
if [ "$WANT_SERVICE" = 1 ]; then
    ./svc.sh install
    ./svc.sh start
    say "Installed and started as a launchd service (runs without anyone logged in)."
    say "Manage with: ./svc.sh stop | start | uninstall  (from ${INSTALL_DIR})"
else
    say "Start it for a trial run: cd '${INSTALL_DIR}' && ./run.sh"
    say "For hands-off releases install it as a service:"
    say "  cd '${INSTALL_DIR}' && ./svc.sh install && ./svc.sh start"
    say "(the service keeps running when nobody is logged in)"
fi

say ""
say "At build time this machine must be on the network and awake —"
say "no secrets were installed on it. Run 'caffeinate -dis' during a"
say "release, or install the runner as a service."
exit 0
