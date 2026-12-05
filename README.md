# LightWeaver for macOS

A native macOS Jellyfin client built with Swift 6, SwiftUI and an embedded libmpv player.
LightWeaver owns the player window and its `CAMetalLayer` and hands that layer to mpv
(`vo=gpu-next` over MoltenVK), so HDR10 and HLG reach Core Animation's EDR pipeline directly
instead of passing through UI-framework compositing.

LightWeaver is a family of per-platform native clients rather than one cross-platform build.
The Windows client is [LightWeaver-Windows](https://github.com/oss96/LightWeaver-Windows).

## Features

- **Playback and HDR.** Direct play through embedded libmpv with resume, a transcoding
  fallback, alternate versions, quality tiers, playback speed, chapters, trickplay seek
  previews, intro and credits skip, Up Next, audio output selection, volume normalization and
  subtitle styling with a timing offset. HDR10 and HLG pass to macOS EDR, with a manual peak
  override in Settings.
- **Jellyfin.** Several servers and user profiles with tokens in the Keychain, Quick Connect,
  SyncPlay groups, Home rows, a filtered library grid with an A–Z rail, search and advanced
  search, person pages and a play queue.
- **Downloads and offline.** Download a title with the version, quality and tracks you choose,
  and keep playing downloads when the server can't be reached.
- **Native interface.** Liquid Glass controls following [DESIGN.md](DESIGN.md), rebindable
  player shortcuts, media keys and Now Playing, and redacted diagnostic logs.

## Requirements

- macOS 26 on Apple Silicon.
- A Jellyfin server.
- Xcode and [Homebrew](https://brew.sh) to build from source.

## Install

### Download

Each [release](https://github.com/oss96/LightWeaver-macOS/releases) carries a zipped
`LightWeaver.app`. It is not notarized, so macOS blocks it on first launch: unzip it, move it to
`/Applications`, open it once, then allow it in System Settings › Privacy & Security ›
Open Anyway. Alternatively remove the quarantine flag yourself:

```bash
xattr -dr com.apple.quarantine /Applications/LightWeaver.app
```

### Build from source

A locally built app is never quarantined, so it opens without a prompt.

```bash
make bootstrap   # install the build tools through Homebrew
make mpv         # build the dynamic LGPLv3 Libmpv.xcframework (once, before anything else)
make build       # generate LightWeaver.xcodeproj and build Debug
make install     # build Release and install it to /Applications
make check       # lint, unit tests and the libmpv and HDR harnesses
```

Builds are signed with an Apple Development certificate. Set `DEVELOPMENT_TEAM` in
`project.yml` to your own team identifier first (Xcode › Settings › Accounts).

## License

LightWeaver's own code is released under the [Zero-Clause BSD license](LICENSE).

The app bundles libmpv, licensed under the GNU Lesser General Public License v3, as a dynamic
library at `LightWeaver.app/Contents/Frameworks/Libmpv.framework`. You may replace it with your
own build. [`Vendor/mpv`](Vendor/mpv/README.md) holds the pinned recipe that builds it from
source. The bundled fonts are licensed under the SIL Open Font License; their licenses are in
`Sources/LightWeaverUI/Resources/FontLicenses`.
