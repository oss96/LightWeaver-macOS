import ctypes
import math
import struct
import sys
import tempfile
import time
import wave
from pathlib import Path


def normalized_peak(path):
    data = path.read_bytes()
    assert data[:4] == b"RIFF" and data[8:12] == b"WAVE", "no decoded WAVE output"
    position = 12
    encoding = None
    samples = b""
    while position + 8 <= len(data):
        kind, size = struct.unpack_from("<4sI", data, position)
        body = data[position + 8:position + 8 + size]
        if kind == b"fmt ":
            encoding, channels, rate, _, _, bits = struct.unpack_from("<HHIIHH", body)
            if encoding == 0xFFFE:
                encoding = struct.unpack_from("<H", body, 24)[0]
            assert channels == 1 and rate == 48000, "unexpected audio output layout"
        elif kind == b"data":
            samples = body
        position += 8 + size + size % 2
    assert encoding is not None and samples, "no decoded audio samples"
    if encoding == 3 and bits == 32:
        values = [abs(value[0]) for value in struct.iter_unpack("<f", samples)]
    elif encoding == 1 and bits in (16, 32):
        code = "<h" if bits == 16 else "<i"
        values = [abs(value[0]) / (1 << (bits - 1)) for value in struct.iter_unpack(code, samples)]
    else:
        raise AssertionError(f"unsupported output format {encoding}/{bits}")
    assert len(values) >= 23 * 48000, "decoded audio was truncated"
    return max(values)


def verify(binary):
    lib = ctypes.CDLL(str(binary))
    lib.mpv_create.restype = ctypes.c_void_p
    lib.mpv_initialize.argtypes = [ctypes.c_void_p]
    lib.mpv_set_option_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
    lib.mpv_set_property_string.argtypes = lib.mpv_set_option_string.argtypes
    lib.mpv_get_property_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lib.mpv_get_property_string.restype = ctypes.c_void_p
    lib.mpv_command.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_char_p)]
    lib.mpv_free.argtypes = [ctypes.c_void_p]
    lib.mpv_terminate_destroy.argtypes = [ctypes.c_void_p]
    handle = lib.mpv_create()
    assert handle, "mpv_create failed"

    def property_value(name):
        pointer = lib.mpv_get_property_string(handle, name.encode())
        if not pointer:
            return None
        try:
            return ctypes.string_at(pointer).decode()
        finally:
            lib.mpv_free(pointer)

    def wait_for(predicate, description):
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline:
            if predicate():
                return
            time.sleep(0.01)
        raise AssertionError(description)

    with tempfile.TemporaryDirectory(prefix="lightweaver-normalizer-") as directory:
        source = Path(directory) / "source.wav"
        output = Path(directory) / "normalized.wav"
        frames = b"".join(
            struct.pack("<h", round(1638 * math.sin(2 * math.pi * 440 * index / 48000)))
            for index in range(24 * 48000)
        )
        with wave.open(str(source), "wb") as audio:
            audio.setparams((1, 2, 48000, 0, "NONE", "not compressed"))
            audio.writeframes(frames)
        try:
            options = {
                "config": "no", "vo": "null", "ao": "pcm", "ao-pcm-file": str(output),
                "audio-display": "no", "pause": "yes", "idle": "yes",
                "af": "lavfi=[dynaudnorm]",
            }
            for name, value in options.items():
                assert lib.mpv_set_option_string(handle, name.encode(), value.encode()) >= 0, name
            assert lib.mpv_initialize(handle) >= 0, "mpv_initialize failed"
            args = (ctypes.c_char_p * 4)(b"loadfile", str(source).encode(), b"replace", None)
            assert lib.mpv_command(handle, args) >= 0, "loadfile failed"
            wait_for(lambda: property_value("current-ao") == "pcm", "no audio output initialized")
            active = property_value("af")
            assert active and "dynaudnorm" in active, "normalizer is absent from active filters"
            assert lib.mpv_set_property_string(handle, b"pause", b"no") >= 0, "unpause failed"
            wait_for(lambda: property_value("idle-active") == "yes", "audio decode did not finish")
        finally:
            lib.mpv_terminate_destroy(handle)
        peak = normalized_peak(output)
        assert 0.1 < peak <= 1.0, f"normalizer did not amplify the 0.05 input peak: {peak:.4f}"
        print(f"normalizer: active lavfi dynaudnorm, decoded 24s PCM, peak 0.05 -> {peak:.4f}")


if __name__ == "__main__":
    verify(Path(sys.argv[1]).resolve())
