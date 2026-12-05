#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

PROBE_DIR="${LIGHTWEAVER_PROBE_DIR:-/tmp/lightweaver-hdr-probe}"
mkdir -p "$PROBE_DIR"
swiftc -parse-as-library -swift-version 6 -warnings-as-errors \
    Scripts/HDRPixelProbe.swift -o "$PROBE_DIR/hdr-pixel-probe"
exec "$PROBE_DIR/hdr-pixel-probe" "$@"
