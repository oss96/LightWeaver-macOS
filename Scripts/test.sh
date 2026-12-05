#!/usr/bin/env bash
#
# Runs the tier-1 test suites: in-memory only, no windows, no input focus. Safe unattended.
#
# The on-screen XCUITest suite is deliberately NOT reachable from here. Per AGENTS.md §1 it
# hijacks the cursor and keyboard focus of the live desktop session, so it only ever runs
# from an explicit, separately confirmed invocation.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

export LIGHTWEAVER_MPV_MUTE=1
export LIGHTWEAVER_MPV_NO_AUDIO=1

swift test --disable-sandbox --no-parallel "$@"
