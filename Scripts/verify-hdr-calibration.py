#!/usr/bin/env python3
import argparse
import json
import math
import statistics
import struct
import subprocess


def pq_nits(code):
    signal = (code - 64) / 876
    power = signal ** (32 / 2523)
    return 10000 * (max(power - 3424 / 4096, 0) / (2413 / 128 - 2392 / 128 * power)) ** (16384 / 2610)


def verify(source, reports):
    metadata = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0",
        "-show_entries", "stream=width,height,pix_fmt,color_transfer,color_primaries,color_range",
        "-of", "json", source,
    ]))["streams"][0]
    if (metadata.get("pix_fmt") != "yuv420p10le"
            or metadata.get("color_transfer") != "smpte2084"
            or metadata.get("color_primaries") != "bt2020"
            or metadata.get("color_range") != "tv"):
        raise ValueError("Calibration requires limited-range 10-bit BT.2020 PQ gray bars.")
    width, height = metadata["width"], metadata["height"]
    decoded = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", source, "-frames:v", "1",
        "-pix_fmt", "yuv420p10le", "-f", "rawvideo", "pipe:1",
    ])
    if len(decoded) != width * height * 3:
        raise ValueError("Unexpected decoded frame size.")
    samples = struct.unpack("<" + "H" * (len(decoded) // 2), decoded)
    chroma = samples[width * height:]
    if max(abs(sample - 512) for sample in chroma) > 3:
        raise ValueError("Calibration source must contain neutral gray bars.")
    captures = []
    identity = None
    previous_nits = 0
    for index, filename in enumerate(reports):
        with open(filename, encoding="utf-8") as handle:
            capture = json.load(handle)
        current_identity = (capture["processID"], capture["windowID"])
        if identity is not None and current_identity != identity:
            raise ValueError("Calibration captures must belong to the same player window.")
        identity = current_identity
        if (capture["capturePreset"] != "canonicalHDRDisplay"
                or not capture["captureFloatComponents"]
                or capture["captureBitsPerComponent"] < 16):
            raise ValueError("Calibration requires canonical floating-point HDR captures.")
        left = int(width * (index + 0.25) / 4)
        right = int(width * (index + 0.75) / 4)
        codes = [samples[row * width + column]
                 for row in range(height // 3, height * 2 // 3)
                 for column in range(left, right)]
        if max(codes) - min(codes) > 3:
            raise ValueError("Each calibration bar must have uniform decoded luminance.")
        nits = pq_nits(statistics.median(codes))
        if nits <= previous_nits:
            raise ValueError("Calibration bars must increase in luminance from left to right.")
        previous_nits = nits
        measured = capture["pixels"]["medianLuminance"]
        if not math.isfinite(measured) or measured <= 0:
            raise ValueError("Capture has no valid positive luminance.")
        expected = nits / 100
        error = abs(measured / expected - 1)
        captures.append({"decodedNits": nits, "expectedLinearLuminance": expected,
                         "capturedLinearLuminance": measured, "relativeError": error})
    print(json.dumps({"bars": captures, "tolerance": 0.03,
                      "passed": all(bar["relativeError"] <= 0.03 for bar in captures)}, indent=2))
    if any(bar["relativeError"] > 0.03 for bar in captures):
        raise ValueError("Canonical HDR luminance differs from decoded PQ by more than 3%.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source")
    parser.add_argument("captures", nargs=4)
    args = parser.parse_args()
    verify(args.source, args.captures)


if __name__ == "__main__":
    main()
