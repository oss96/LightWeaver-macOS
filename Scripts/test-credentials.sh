#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

if [[ "${1:-}" == "sign-app" ]]; then
    if [[ $# -ne 2 ]]; then
        printf '%s\n' 'Usage: Scripts/test-credentials.sh sign-app /path/to/LightWeaverVerification.app' >&2
        exit 1
    fi
    app="$2"
    if [[ "$app" != */LightWeaverVerification.app || ! -d "$app" ]]; then
        printf '%s\n' 'Error: Target must be an existing LightWeaverVerification.app bundle.' >&2
        exit 1
    fi
    plist="$app/Contents/Info.plist"
    if [[ ! -f "$plist" ]]; then
        printf '%s\n' "Error: Missing Info.plist at $plist" >&2
        exit 1
    fi
    bundle_id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$plist" 2>/dev/null || true)
    if [[ "$bundle_id" != "com.ossalali.LightWeaver.UIVerification" ]]; then
        printf '%s\n' "Error: Bundle identifier must be com.ossalali.LightWeaver.UIVerification, got '$bundle_id'" >&2
        exit 1
    fi
    binary="$app/Contents/MacOS/LightWeaverVerification"
    if [[ ! -x "$binary" ]]; then
        printf '%s\n' "Error: Missing executable binary at $binary" >&2
        exit 1
    fi
    codesign --force --sign 'Apple Development' \
        --preserve-metadata=entitlements,identifier "$app"
    codesign --verify --deep --strict "$app"
    printf '%s\n' "Signed and verified $app with Apple Development."
    exit 0
fi

helper=.build/arm64-apple-macosx/debug/lightweaver-test-credentials
if [[ ! -x "$helper" ]]; then
    printf '%s\n' 'Build the helper first: swift build --product lightweaver-test-credentials' >&2
    exit 1
fi
codesign --force --sign 'Apple Development' \
    --identifier com.ossalali.LightWeaver.TestCredentials "$helper"
exec "$helper" "$@"
