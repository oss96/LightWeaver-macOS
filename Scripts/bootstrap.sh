#!/usr/bin/env bash
#
# Installs the toolchain LightWeaver's build needs. Idempotent.

set -euo pipefail

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

command -v brew >/dev/null || {
    printf 'error: Homebrew is required. See https://brew.sh\n' >&2
    exit 1
}

# xcodegen  — generates LightWeaver.xcodeproj from project.yml
# swiftlint — lint gate
# xcbeautify— readable xcodebuild output
# meson/ninja/nasm/pkg-config/cmake/wget — libmpv and its dependency builds
PACKAGES=(xcodegen swiftlint xcbeautify meson ninja nasm pkg-config cmake wget)

MISSING=()
for package in "${PACKAGES[@]}"; do
    brew list --formula "$package" >/dev/null 2>&1 || MISSING+=("$package")
done

if [[ ${#MISSING[@]} -eq 0 ]]; then
    log "Toolchain already complete."
else
    log "Installing: ${MISSING[*]}"
    brew install "${MISSING[@]}"
fi

# Ensure the self-signed code-signing certificate exists in the login keychain.
"$(dirname "${BASH_SOURCE[0]}")/setup-certificate.sh"

log "Xcode: $(xcodebuild -version | head -1)"
log "Swift: $(swift --version 2>&1 | head -1)"
log "Next: 'make mpv' to build libmpv, then 'make build'."
