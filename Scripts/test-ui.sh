#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

MODE="${1:---build}"
[[ $# -eq 0 ]] || shift
case "$MODE" in
    --build) ACTION=build-for-testing ;;
    --run)
        [[ "${LIGHTWEAVER_UI_TEST_APPROVED:-}" == "1" ]] || {
            printf 'error: on-screen UI tests require explicit approval; set LIGHTWEAVER_UI_TEST_APPROVED=1 after approval.\n' >&2
            exit 1
        }
        ACTION=test
        ;;
    *) printf 'usage: %s [--build|--run] [xcodebuild options]\n' "$0" >&2; exit 1 ;;
esac

./Scripts/setup-certificate.sh
./Scripts/generate.sh
RUN_DIRECTORY="${LIGHTWEAVER_UI_RUN_DIRECTORY:-$(mktemp -d /tmp/lightweaver-ui-XXXXXXXX)}"
mkdir -p "$RUN_DIRECTORY"
FIXTURE_URL="http://127.0.0.1:1"
FIXTURE_PID=""
cleanup() {
    if [[ -n "$FIXTURE_PID" ]]; then
        kill "$FIXTURE_PID" 2>/dev/null || true
        wait "$FIXTURE_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT

if [[ "$MODE" == "--run" ]]; then
    PYTHONDONTWRITEBYTECODE=1 python3 Scripts/jellyfin-fixture.py \
        --port 0 --directory "$RUN_DIRECTORY/media" \
        > "$RUN_DIRECTORY/fixture.log" 2>&1 &
    FIXTURE_PID=$!
    for ((attempt=0; attempt<600; attempt++)); do
        FIXTURE_URL="$(sed -n 's/^Jellyfin fixture ready at //p' "$RUN_DIRECTORY/fixture.log" | tail -n 1)"
        [[ -z "$FIXTURE_URL" ]] || break
        kill -0 "$FIXTURE_PID" 2>/dev/null || {
            cat "$RUN_DIRECTORY/fixture.log" >&2
            exit 1
        }
        sleep 0.5
    done
    [[ -n "$FIXTURE_URL" ]] || { printf 'error: fixture startup timed out.\n' >&2; exit 1; }
fi

printf 'UI verification artifacts: %s\n' "$RUN_DIRECTORY"
RESULT_BUNDLE="$RUN_DIRECTORY/$ACTION-$(date -u +%Y%m%d-%H%M%S)-$$.xcresult"
xcodebuild -project LightWeaver.xcodeproj -scheme LightWeaverUIAutomation \
    -configuration Debug -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$RUN_DIRECTORY/DerivedData" \
    -resultBundlePath "$RESULT_BUNDLE" \
    -parallel-testing-enabled NO \
    "LIGHTWEAVER_UI_FIXTURE_URL=$FIXTURE_URL" \
    "LIGHTWEAVER_UI_STORAGE_ROOT=$RUN_DIRECTORY/storage" \
    "$ACTION" "$@"
