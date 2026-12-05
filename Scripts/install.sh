#!/usr/bin/env bash
#
# Builds Release and installs the app.
#
# This is LightWeaver's primary install path, not a convenience wrapper. Without an Apple
# Developer ID the app cannot be notarized, and a *downloaded* build is quarantined and
# blocked by Gatekeeper until approved by hand. A locally built app is never quarantined,
# so building on the machine that runs it sidesteps the problem entirely rather than
# working around it.
#
# INSTALL_DIR overrides the destination (default /Applications).

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

INSTALL_DIR="${INSTALL_DIR:-/Applications}"

./Scripts/build.sh Release

PRODUCTS_DIR="$(
    xcodebuild -project LightWeaver.xcodeproj -scheme LightWeaver -configuration Release \
        -destination 'platform=macOS,arch=arm64' -showBuildSettings 2>/dev/null \
        | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2; exit}'
)"
APP="$PRODUCTS_DIR/LightWeaver.app"
[[ -d "$APP" ]] || { printf 'error: no app bundle at %s\n' "$APP" >&2; exit 1; }

mkdir -p "$INSTALL_DIR"
DEST="$INSTALL_DIR/LightWeaver.app"

# rsync --delete rather than cp: a stale file left behind from a previous version inside
# the bundle invalidates the code signature.
rsync -a --delete "$APP/" "$DEST/"

# The freshly copied bundle keeps its signature; verify it survived the copy,
# because an invalid signature fails at launch with no useful message.
codesign --verify --deep --strict "$DEST" \
    || { printf 'error: signature invalid after copy\n' >&2; exit 1; }

printf '\033[1;34m==>\033[0m Installed %s\n' "$DEST"
printf '    libmpv: %s\n' "$(du -h "$DEST/Contents/Frameworks/Libmpv.framework/Versions/A/Libmpv" | cut -f1)"
