#!/usr/bin/env bash
#
# Builds Vendor/mpv/artifacts/Libmpv.xcframework: a dynamic, LGPLv3-only libmpv for
# arm64 macOS. See README.md for why this is a dylib and not MPVKit's published static
# archive.
#
# Usage: build.sh [--verify-only]

set -euo pipefail

VENDOR_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$VENDOR_DIR/src"
ARTIFACT_DIR="$VENDOR_DIR/artifacts"
XCFRAMEWORK="$ARTIFACT_DIR/Libmpv.xcframework"
VERIFY_ONLY=0
CLEAN=0
for arg in "$@"; do
    case "$arg" in
        --verify-only) VERIFY_ONLY=1 ;;
        --clean)       CLEAN=1 ;;
        *)             printf 'usage: build.sh [--verify-only] [--clean]\n' >&2; exit 2 ;;
    esac
done

# MPVKIT_PIN is plain KEY=value plus comments, so it sources directly. Process
# substitution is deliberately avoided here: `source <(...)` races the subshell
# and intermittently reads an empty fd.
# shellcheck disable=SC1091
set -a; source "$VENDOR_DIR/MPVKIT_PIN"; set +a

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Edits applied to the pinned MPVKit checkout. Each asserts on its target text:
# if a pin bump moves the source, the build fails loudly rather than silently
# reverting to a static (and therefore §4(d)(1)-encumbered) libmpv.
# ---------------------------------------------------------------------------

apply_arm64_only() {
    local file="$SRC_DIR/Sources/BuildScripts/XCFrameworkBuild/base.swift"
    perl -0pi -e 's{
        case\ \.macos:\n
        \s*//[^\n]*\n
        \s*\#if\ arch\(x86_64\)\n
        \s*return\ \[\.x86_64,\ \.arm64\]\n
        \s*\#else\n
        \s*return\ \[\.arm64,\ \.x86_64\]\n
        \s*\#endif\n
    }{case .macos:\n            // LightWeaver: Apple Silicon only (D1). An x86_64 slice doubles the\n            // build for a slice the app never loads.\n            return [.arm64]\n}x' "$file"
    grep -q 'LightWeaver: Apple Silicon only' "$file" \
        || fail "arm64-only edit did not apply — MPVKit sources moved under pin $MPVKIT_TAG"
}

apply_shared_libmpv() {
    local file="$SRC_DIR/Sources/BuildScripts/XCFrameworkBuild/main.swift"
    perl -0pi -e 's{("-Dlibmpv=true",\n)}
                   {$1            "-Ddefault_library=shared",  // LightWeaver: LGPLv3 §4(d)(0)\n}x' "$file"
    grep -q -- '-Ddefault_library=shared' "$file" \
        || fail "shared-libmpv edit did not apply — MPVKit sources moved under pin $MPVKIT_TAG"
}

apply_wget_retries() {
    # MPVKit downloads prebuilt dependency archives with a bare `wget` wrapped in `try!`,
    # so a single transient network blip aborts the whole build with a Swift trap. There
    # are ~20 such downloads; without retries the build is a coin flip.
    local file="$SRC_DIR/Sources/BuildScripts/XCFrameworkBuild/base.swift"
    perl -pi -e 's/\Qarguments: ["-q", "-O", tmpChecksum.path\E/arguments: ["-q", "--tries=5", "--waitretry=5", "--timeout=30", "-O", tmpChecksum.path/' "$file"
    perl -pi -e 's/\Qarguments: ["-O", outputFileName\E/arguments: ["--tries=5", "--waitretry=5", "--timeout=30", "-O", outputFileName/' "$file"
    [[ "$(grep -c -- '--waitretry=5' "$file")" == "2" ]] \
        || fail "wget retry edit did not apply to both call sites — MPVKit sources moved under pin $MPVKIT_TAG"
}

apply_audio_normalizer() {
    local file="$SRC_DIR/Sources/BuildScripts/XCFrameworkBuild/main.swift"
    if ! grep -q -- '"--enable-filter=dynaudnorm"' "$file"; then
        perl -0pi -e 's{"--enable-filter=bwdif", "--enable-filter=delogo",}{"--enable-filter=bwdif", "--enable-filter=delogo", "--enable-filter=dynaudnorm",}' "$file"
    fi
    [[ "$(grep -c -- '"--enable-filter=dynaudnorm"' "$file")" == "1" ]] \
        || fail "audio-normalizer edit did not apply exactly once under pin $MPVKIT_TAG"
}

# ---------------------------------------------------------------------------
# Gates. These are correctness checks on the shipped artifact, not style checks.
# ---------------------------------------------------------------------------

gate_is_dynamic() {
    local binary="$1"
    local kind
    kind="$(file -b "$binary")"
    case "$kind" in
        *"dynamically linked shared library"*) log "linkage: dynamic ✓" ;;
        *"ar archive"*) fail "artifact is a STATIC archive — the shared flip regressed; \
this build would put LightWeaver under LGPLv3 §4(d)(1). Refusing to publish it." ;;
        *) fail "unrecognized artifact type: $kind" ;;
    esac
}

gate_no_external_dylibs() {
    # A shippable dylib may only depend on OS-provided libraries. A leaked
    # /opt/homebrew or /usr/local path means the app breaks on any machine but
    # this one, and drags in a dependency we never license-reviewed.
    local binary="$1" leaked
    leaked="$(otool -L "$binary" | tail -n +2 | awk '{print $1}' \
        | grep -E '^(/opt/homebrew|/usr/local|/opt/local)' || true)"
    if [[ -n "$leaked" ]]; then
        printf '%s\n' "$leaked" >&2
        fail "libmpv links non-system dylibs (above) — not redistributable"
    fi
    log "external dylibs: none ✓"
}

gate_no_gpl_components() {
    # MPVKit's GPL path is opt-in (enable-gpl / libsmbclient). Prove it stayed off:
    # a GPL libmpv would make LightWeaver's own code GPL, defeating D9 entirely.
    local binary="$1"
    if nm -gU "$binary" 2>/dev/null | grep -qi 'smbc_'; then
        fail "libmpv exports libsmbclient symbols — a GPL component was linked in"
    fi
    if strings "$binary" | grep -q 'GPL version 2 or later'; then
        fail "libmpv reports a GPL build — expected LGPL (mpv -Dgpl=false)"
    fi
    log "GPL components: none ✓"
}

gate_install_name() {
    local binary="$1" want="@rpath/Libmpv.framework/Versions/A/Libmpv" got
    got="$(otool -D "$binary" | tail -1 | tr -d ' ')"
    [[ "$got" == "$want" ]] || fail "install_name is '$got', expected '$want'"
    log "install_name: $got ✓"
}

verify() {
    local binary
    binary="$(find "$XCFRAMEWORK" -type f -path '*/Libmpv.framework/Versions/A/Libmpv' \
        -print -quit 2>/dev/null || true)"
    [[ -n "$binary" ]] || fail "no artifact under $XCFRAMEWORK — run 'make mpv' first"
    log "Verifying $binary"
    gate_is_dynamic "$binary"
    gate_install_name "$binary"
    gate_no_external_dylibs "$binary"
    gate_no_gpl_components "$binary"
    python3 "$VENDOR_DIR/verify-normalizer.py" "$binary" \
        || fail "shipped libmpv cannot normalize decoded audio"
    log "All gates passed. Artifact is LGPLv3 §4(d)(0)-compliant and redistributable."
}

if [[ $VERIFY_ONLY == 1 ]]; then
    verify
    exit 0
fi

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

for tool in meson ninja nasm pkg-config cmake; do
    command -v "$tool" >/dev/null || fail "missing '$tool' — run 'make bootstrap'"
done

# The dependency downloads and FFmpeg compile make this build long enough that a
# transient failure must not cost the whole run. A checkout at the pinned commit with the
# edit marker present is reused as-is; `--clean` forces a fresh one.
EDIT_MARKER="$SRC_DIR/.lightweaver-edits-applied"
if [[ $CLEAN == 0 && -f "$EDIT_MARKER" && -d "$SRC_DIR/.git" ]] \
    && [[ "$(git -C "$SRC_DIR" rev-parse HEAD)" == "$MPVKIT_COMMIT" ]]; then
    log "Reusing checkout at $MPVKIT_COMMIT (edits applied) — pass --clean to start over"
else
    log "Cloning MPVKit $MPVKIT_TAG"
    rm -rf "$SRC_DIR"
    git clone --quiet --depth 1 --branch "$MPVKIT_TAG" "$MPVKIT_REPO" "$SRC_DIR"
    actual="$(git -C "$SRC_DIR" rev-parse HEAD)"
    [[ "$actual" == "$MPVKIT_COMMIT" ]] \
        || fail "MPVKit $MPVKIT_TAG is $actual, pinned to $MPVKIT_COMMIT — tag was moved"

    log "Applying LightWeaver build edits"
    apply_arm64_only
    apply_shared_libmpv
    apply_wget_retries
    touch "$EDIT_MARKER"
fi

apply_audio_normalizer

log "Installing LightWeaver libmpv patches"
cp "$VENDOR_DIR"/patches/libmpv/*.patch "$SRC_DIR/Sources/BuildScripts/patch/libmpv/"
rm -rf "$SRC_DIR/dist/libmpv-$MPV_VERSION"

log "Building libmpv (mpv $MPV_VERSION, FFmpeg $FFMPEG_VERSION) — this takes a while"
( cd "$SRC_DIR" && make build platform=macos )

log "Locating built framework"
framework="$(find "$SRC_DIR" -type d -name 'Libmpv.framework' -path '*macos*' -print -quit)"
[[ -n "$framework" ]] || fail "no Libmpv.framework produced under $SRC_DIR"

binary="$framework/Versions/A/Libmpv"
[[ -f "$binary" ]] || binary="$framework/Libmpv"
[[ -f "$binary" ]] || fail "no Libmpv binary inside $framework"
gate_is_dynamic "$binary"

log "Setting install_name and re-signing"
install_name_tool -id "@rpath/Libmpv.framework/Versions/A/Libmpv" "$binary"
codesign --force --sign - --timestamp=none "$binary"

log "Assembling xcframework"
rm -rf "$XCFRAMEWORK"
mkdir -p "$ARTIFACT_DIR"
xcodebuild -quiet -create-xcframework -framework "$framework" -output "$XCFRAMEWORK"

verify
