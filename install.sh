#!/bin/bash
# Healthy Pops installer.
#
#   curl -fsSL https://github.com/ThusharaSampath/healthy-pops/releases/latest/download/install.sh | bash
#
# Options (env vars, or flags after `bash -s --`):
#   HEALTHYPOPS_VERSION=1.2.0   install a specific release instead of the latest
#   --uninstall                 quit the app, remove it and its settings
#
# Installs to /Applications, or ~/Applications if /Applications isn't writable.
# The same script is used by the app's "Check for Updates".
set -euo pipefail

REPO="ThusharaSampath/healthy-pops"
APP_NAME="Healthy Pops.app"
BUNDLE_ID="com.local.lookaway"

say()  { printf '\033[1;35m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

quit_app() {
    pkill -x HealthyPops 2>/dev/null || true
    pkill -x LookAway 2>/dev/null || true   # the app's name before the rename
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        pgrep -x HealthyPops >/dev/null 2>&1 || return 0
        sleep 0.5
    done
    pkill -9 -x HealthyPops 2>/dev/null || true
}

[[ "$(uname -s)" == "Darwin" ]] || fail "Healthy Pops is a macOS app."
major="$(sw_vers -productVersion | cut -d. -f1)"
(( major >= 13 )) || fail "Healthy Pops needs macOS 13 or later (you have $(sw_vers -productVersion))."

if [[ "${1:-}" == "--uninstall" ]]; then
    say "Uninstalling Healthy Pops"
    quit_app
    rm -rf "/Applications/$APP_NAME" "$HOME/Applications/$APP_NAME" "/Applications/Look Away.app"
    defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
    say "Removed. If you had Launch at Login on, macOS drops it automatically."
    exit 0
fi

VERSION="${HEALTHYPOPS_VERSION:-latest}"
if [[ "$VERSION" == "latest" ]]; then
    BASE="https://github.com/$REPO/releases/latest/download"
else
    BASE="https://github.com/$REPO/releases/download/v${VERSION#v}"
fi

WORK="$(mktemp -d -t healthypops)"
trap 'rm -rf "$WORK"' EXIT

say "Downloading Healthy Pops ($VERSION)"
curl -fsSL --retry 2 -o "$WORK/HealthyPops.zip" "$BASE/HealthyPops.zip" \
    || fail "Download failed: $BASE/HealthyPops.zip"
curl -fsSL --retry 2 -o "$WORK/HealthyPops.zip.sha256" "$BASE/HealthyPops.zip.sha256" \
    || fail "Download failed: $BASE/HealthyPops.zip.sha256"

say "Verifying checksum"
(cd "$WORK" && shasum -a 256 -c HealthyPops.zip.sha256 >/dev/null) || fail "Checksum mismatch. Try again."

ditto -x -k "$WORK/HealthyPops.zip" "$WORK/unzipped"
[[ -d "$WORK/unzipped/$APP_NAME" ]] || fail "The download doesn't contain $APP_NAME."

DEST="/Applications"
if [[ ! -w "$DEST" ]]; then
    DEST="$HOME/Applications"
    mkdir -p "$DEST"
fi

say "Installing to $DEST"
quit_app
rm -rf "$DEST/$APP_NAME" "/Applications/Look Away.app" 2>/dev/null || true
ditto "$WORK/unzipped/$APP_NAME" "$DEST/$APP_NAME"
# Not notarized: clear the download flag so Gatekeeper doesn't block the first launch.
xattr -dr com.apple.quarantine "$DEST/$APP_NAME" 2>/dev/null || true

say "Opening Healthy Pops"
open "$DEST/$APP_NAME"
say "Done. It lives in your menu bar. Settings are under its menu."
