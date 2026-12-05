# Vendored libmpv build

This directory builds the `Libmpv.xcframework` that LightWeaver links against. It exists
because of a licensing constraint, not a technical preference.

## Why LightWeaver builds its own libmpv

`libmpv` is LGPLv3. LightWeaver's own code is not, and D9 keeps it that way. LGPLv3 §4
permits combining LGPL and non-LGPL code only if the recipient can replace the LGPL part
with a modified build and still get a working application. §4(d)(0) satisfies that with a
shared library the user can swap; §4(d)(1) satisfies it only by also publishing LightWeaver's
own object code plus relinking tooling with every release.

MPVKit's published `Libmpv.xcframework` contains **static** archives — its build passes
`--disable-shared`, and `file` reports `current ar archive` for every slice. Consuming it
as-published puts LightWeaver under §4(d)(1).

So LightWeaver builds libmpv as a **dynamic library**, embedded at
`LightWeaver.app/Contents/Frameworks/Libmpv.framework`. A user replaces that one file and
the app runs against their libmpv. That is §4(d)(0), and it needs nothing further from the
release pipeline.

libmpv's own LGPL dependencies (FFmpeg-LGPL, libplacebo, fribidi, gnutls, nettle, gmp,
libbluray) are absorbed **into** that dylib. Replacing the dylib replaces them too, so
§4(d)(0) covers the whole LGPL surface at once. The GPL-only components MPVKit can
optionally build (`enable-gpl`, libsmbclient) are never enabled — see the provenance gate
in `build.sh`.

## How it works

`build.sh` clones MPVKit at the commit pinned in `MPVKIT_PIN`, applies two edits, and runs
MPVKit's own build:

1. **Apple Silicon only** — `PlatformType.architectures` for macOS returns `[.arm64]`.
   D1 is arm64-only; an x86_64 slice doubles the build for a slice nothing loads.
2. **Shared libmpv** — `-Ddefault_library=shared` on the mpv meson setup. MPVKit's meson
   cross file sets `default_library = 'static'` globally; the command-line option overrides
   it for libmpv alone, so every dependency stays static and gets absorbed into one
   swappable dylib.

Both edits assert on their target text and hard-fail if MPVKit's sources have moved,
so a pin bump can never silently produce a static build again.

`patches/libmpv/` holds LightWeaver's own mpv patches. `build.sh` copies them next to
MPVKit's patch set, where MPVKit applies every `*.patch` in name order to a fresh mpv
checkout, and it discards the previous mpv checkout on each run so the set always applies.

- `0004-moltenvk-report-drawable-resize.patch` — the `moltenvk` context reports
  `VO_EVENT_RESIZE` when the `CAMetalLayer`'s `drawableSize` changes. MPVKit's context
  only sizes the swapchain on video reconfig, so a window resize or fullscreen transition
  after playback started left mpv rendering at the old size.

## Usage

    make mpv          # build (long: FFmpeg and ~20 dependencies from source)
    make mpv-verify   # re-run the provenance and linkage gates on an existing artifact

Output: `Vendor/mpv/artifacts/Libmpv.xcframework`, consumed as a binary target by
`Package.swift`. It is not committed — `dist/`, `src/`, and `artifacts/` are all ignored.
