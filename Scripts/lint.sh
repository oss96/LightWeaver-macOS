#!/usr/bin/env bash
#
# Usage: lint.sh [--fix]

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

command -v swiftlint >/dev/null || {
    printf "error: swiftlint not found — run 'make bootstrap'\n" >&2
    exit 1
}

if [[ "${1:-}" == "--fix" ]]; then
    swiftlint --fix --format
    exec swiftlint lint --strict
fi

# --strict promotes warnings to errors so the lint gate cannot drift.
exec swiftlint lint --strict
