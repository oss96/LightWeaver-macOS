# LightWeaver macOS — Agent Guidelines & Rules

## 1. UI Testing Policy (User Confirmation Required)
- **On-Screen E2E UI Tests (XCUITest, UI Automation, ScreenCaptureKit):**
  - **NEVER** execute on-screen E2E UI tests automatically without explicit user confirmation.
  - Because macOS XCUITest synthesizes hardware mouse and keyboard events into the active Aqua desktop session, it disrupts the user by stealing keyboard focus and hijacking the cursor.
  - Whenever an E2E UI test run is proposed, **always prompt the user for pre-confirmation first** before executing.
- **Headless & In-Memory Tests (Always Permitted):**
  - Fast in-memory component tests (`NSHostingView` layouts, view models, state machines), unit tests (`swift test`), and headless runners (`--headless`) do not spawn visible windows or capture input focus and may be run automatically without prior confirmation.

### Jellyfin client verification

- Run `python3 Scripts/jellyfin-fixture.py --port 18976 --directory /tmp/lightweaver-client-verification`
  for a loopback Jellyfin fixture. It requires ffmpeg and generates two media editions, selectable
  audio/subtitles, HLS streams, artwork, and a 451-item movie library. Both login fields are `fixture`.
- Launch the Debug executable directly with an absolute `LIGHTWEAVER_TEST_STORAGE` directory and
  a distinct `LIGHTWEAVER_TEST_PROFILE`. These isolate files, preferences, profiles, and credentials.
  Set `LIGHTWEAVER_MPV_MUTE=1` to keep playback silent, including new players and retries.
- The authenticated `/__requests` journal records requests without authorization headers.
  Authenticated `POST /__control` can inject mutation/transcode failures, limit page sizes, and slow
  downloads. Fixture endpoint tests run with
  `PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s Tests/Fixtures`.
- Run `make check` and `make build`, then observe confirmed watched/favorite changes, idle queue
  actions, episode continuation, incremental pages and server filters, selected editions and tracks,
  automatic/manual recovery, and download pause/resume/delete. Verify offline playback while only
  the fixture server is stopped. Compare the completed file with the selected source.
- Capture decoded video after consecutive initial direct and HLS starts. Transport time advancing
  does not prove video works. Inline loading waits for a visible, laid-out host and overlay because
  a premature load can report `maxImageExtent reported as 0x0` and disable video while audio continues.

## 2. Repository & Commit Invariants
- **Attribution:** Never include `Co-Authored-By` or AI attribution lines in commit messages.
- **Licensing:** Dynamic link to LGPLv3 MPVKit (`libmpv.dylib`); clean-room Swift 6 implementation without copied code.

## 3. Completion Policy
- Work is done when it is **gated** — `make check` and `make build` green — and, for anything a user can see, when it has been observed working in a window. Not when the code exists.
- Scaffolding does not count. The most common review finding in this repo has been a mechanism that read as done and was never reached by a gate. If an item is half-built, say what is missing. A partial with an honest note is useful; a close that has to be walked back is not.
- On-screen runs need the user's go-ahead (§1).

## 4. Carry-forward Caveats
Facts that are not derivable from the code and cost real time when rediscovered.

- **`make mpv` must precede any package resolution.** SwiftPM cannot load the `Libmpv` binary
  target until the xcframework exists, so a fresh clone goes `bootstrap` → `mpv` → `build`.
- **`com.apple.security.cs.disable-library-validation` is load-bearing, not a convenience.**
  Without it the hardened runtime refuses a replacement dylib signed by a different Team ID,
  and the libmpv swap that LGPLv3 §4(d)(0) guarantees does not work.
- **`Generated/` and `LightWeaver.xcodeproj` are generated from `project.yml`** and gitignored.
  `Scripts/generate.sh` marks output read-only, so editing the wrong file fails loudly instead
  of being silently clobbered on the next `make generate`.
- **No CI runner, and none is wanted** — one Mac. `make check` plus the opt-in `make hooks`
  pre-push gate is the whole enforcement story.
- **`gpu-context=macvk` is unused because the design excludes it, not because it is unexplored.**
  `macvk` is the context for mpv owning its own `NSWindow`; LightWeaver gives window and layer
  ownership to the app, and the sibling-view OSD depends on that ownership.
  Adopting `macvk` would put the video in a window the app does not own, forcing the OSD back
  to a separate top-level window kept in bounds-sync — the Windows overlay bug class. So it is
  not an option to weigh: the string is unreferenced as a consequence of the embedding fix,
  which is a loose end in the symbol table and not in the design.
- **HDR/SDR samples are not kept in the repo.** A byte-range prefix of an HEVC/MKV episode
  from any Jellyfin server plays fine, so fetching one is
  `curl -r 0-90000000 -o /tmp/lw-hdr.mkv '<server>/Items/<id>/Download?api_key=…'`. Confirm
  the clip really is HDR before drawing a conclusion from it: `ffprobe` should report
  `color_transfer=smpte2084` and `color_primaries=bt2020`.
- **Playing a file no longer needs a human.** `LIGHTWEAVER_AUTOPLAY=/path/to/file` opens a
  file at launch, alongside the `LIGHTWEAVER_MPV_*` hatches it sits with
  (`DiagnosticAutoplay`, gated by six tests). The route a person uses is File › Open… (⌘O),
  an `NSOpenPanel` that needs a click, so without the hatch every on-screen check is a
  hand-over. The app is unsandboxed, so `/tmp` reads directly.
- **Debug builds are named after their worktree.** `make build` sets the shown name to
  `LightWeaver (<branch>)`, or `LightWeaver (<label>)` with `LIGHTWEAVER_BUILD_LABEL=<label>`,
  so the Dock, ⌘-Tab, the app menu and System Settings › Local Network tell instances apart.
  The bundle identifier, executable and `.app` name stay `LightWeaver`, so profiles, settings
  and Keychain items are shared. Release builds stay plain `LightWeaver`.
- **Driving a test instance on screen, without stealing the owner's session.** The owner's
  installed LightWeaver runs alongside and shares the process and window owner name, so
  target everything by PID. Launch with `open -n -a <Debug .app> --env KEY=VALUE …`: a raw
  binary launch never becomes key, so synthesized keys go nowhere. While another app is
  active, activation is refused anyway; Accessibility still works without focus: setting
  `AXFullScreen` on the window drives the green-button fullscreen path, and `click menu item`
  under Window › Move & Resize performs the same animated tiling as the keyboard shortcut.
  `screencapture -v -V <s> -D <n>` records at about 55 fps, which is enough to see a
  transition frame by frame.
- **`screencapture -l <window>` reads the mpv surface fine.** An earlier note here claimed it
  could not, and used that to explain a black capture. It was wrong: the black was a real bug
  (below), and window capture shows the picture, mpv-rendered subtitles included. It is the
  cheapest on-screen check available — sample a pixel and compare against
  `hostSurfaceBackgroundColor` (`7,8,13`) to tell picture from void mechanically.
- **Three things above the mpv surface break its presentation, all silently.** Measured, not
  reasoned: mpv keeps logging rendered frames, the OSD keeps drawing correctly, and the video
  area falls back to the metal layer's own background colour, so it reads as a broken render
  path when it is a view-hierarchy mistake. Sampling one pixel and comparing against
  `hostSurfaceBackgroundColor` (`7,8,13`) distinguishes picture from void mechanically, and is
  the cheapest check available.
    1. **A view added after libmpv initialises.** The overlay must be attached *and laid out*
       before `startPlayer`. `PlayerWindowController.overlayPrecededPlayerStart` records it and
       a test fails if the order regresses; `PlayerOsdModel` is constructible detached so the
       OSD can be built before a player exists.
    2. **`ProgressView`** — an `NSProgressIndicator` underneath. Blacks out the video even at
       `opacity: 0`. `BufferingIndicator` draws the same thing with shapes.
    3. **`Slider`** — an `NSSlider` underneath, and the one control that *did* respond to input
       before the hit-test fix, for the same reason it broke the picture: it is a real child
       view. `DrawnSlider` draws it and supports click-to-set and dragging from the pressed position.
  **The rule, stated as narrowly as the evidence allows:** an AppKit-backed SwiftUI control
  that materialises a child `NSView` inside the overlay is unsafe. `Menu` is fine, apparently
  because it builds nothing until opened, and a continuously repeating shape animation is fine
  — so it is child views that matter, not animation. A test denylists `NSSlider` and
  `NSProgressIndicator` in the overlay's view tree; it is a record of what has been caught,
  not a proof of safety. **Note an inconsistency rather than hide it:** one earlier run showed
  the picture *with* the `Slider` present, then five consecutive runs showed void. Treat the
  control as unsafe and the intermittency as unexplained.
- **The overlay's click passthrough must be region-based, not identity-based.** Returning nil
  when the hit resolves to the hosting view itself looks right and kills every control:
  SwiftUI draws `Button` and `Menu` without backing views, so a hit on one *is* the hosting
  view. `interactiveBottomInset` is reported by the bar and cleared when it fades, and the
  test asserts both directions — passthrough in the middle, reachability on the bar. The
  earlier version asserted only passthrough, which is why a completely dead transport bar
  passed a green suite.
- **Never add attribution or `Co-Authored-By` lines** to commits.
