#!/usr/bin/env bash
#
# Builds the app bundle. Usage: build.sh [Debug|Release]

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

CONFIGURATION="${1:-Debug}"

./Scripts/setup-certificate.sh

[[ LightWeaver.xcodeproj/project.pbxproj -nt project.yml ]] || ./Scripts/generate.sh

ARGS=(
    -project LightWeaver.xcodeproj
    -scheme LightWeaver
    -configuration "$CONFIGURATION"
    -destination "platform=macOS,arch=arm64"
    build
)

if [[ "$CONFIGURATION" == Debug ]]; then
    LABEL="${LIGHTWEAVER_BUILD_LABEL:-$(git branch --show-current 2>/dev/null || true)}"
    [[ -n "$LABEL" ]] && ARGS+=("LIGHTWEAVER_DISPLAY_NAME=LightWeaver ($LABEL)")
fi

if command -v xcbeautify >/dev/null; then
    set -o pipefail && xcodebuild "${ARGS[@]}" | xcbeautify
else
    xcodebuild "${ARGS[@]}"
fi
