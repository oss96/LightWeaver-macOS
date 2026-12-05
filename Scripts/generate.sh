#!/usr/bin/env bash
#
# Regenerates LightWeaver.xcodeproj from project.yml. Safe to run any time; the project
# file is not committed.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

command -v xcodegen >/dev/null || {
    printf "error: xcodegen not found — run 'make bootstrap'\n" >&2
    exit 1
}

[[ -d Vendor/mpv/artifacts/Libmpv.xcframework ]] || {
    printf "error: Libmpv.xcframework is missing — run 'make mpv' first.\n" >&2
    printf "       SwiftPM cannot resolve the Libmpv binary target without it.\n" >&2
    exit 1
}

# Anything XcodeGen generates by content lives here and nowhere else.
GENERATED_DIR=Generated

# Stale copies from before the files moved out of App/ would be picked up by nothing and
# edited by someone. Fail loudly rather than leaving a decoy.
for stale in App/Info.plist App/LightWeaver.entitlements; do
    [[ -e "$stale" ]] && {
        printf 'error: %s is a stale generated file. Its content now lives in\n' "$stale" >&2
        printf '       project.yml and is written to %s/. Delete the stale file.\n' "$GENERATED_DIR" >&2
        exit 1
    }
done

# XcodeGen cannot overwrite the read-only output of a previous run.
[[ -d "$GENERATED_DIR" ]] && chmod -R u+w "$GENERATED_DIR"

xcodegen generate --spec project.yml

# Mark the output read-only. Editing a generated Info.plist or entitlements file is a
# mistake that costs an entitlement or a licence notice and leaves no trace; this turns it
# into an immediate "Permission denied" instead.
if [[ -d "$GENERATED_DIR" ]]; then
    chmod -R a-w "$GENERATED_DIR"
    printf 'Generated (read-only): %s\n' "$(ls "$GENERATED_DIR" | tr '\n' ' ')"
fi
