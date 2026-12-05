#!/usr/bin/env bash
#
# Points core.hooksPath at Scripts/hooks so the gate is version-controlled rather than
# living untracked in .git/hooks.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

git config core.hooksPath Scripts/hooks
printf 'Installed: core.hooksPath = Scripts/hooks\n'
printf 'Remove with: git config --unset core.hooksPath\n'
