# Design

Source: Claude Design project "Screen-group design spec", handed off 2026-10-22, stored in `design/claude-design/`.
Token values: `Sources/LightWeaverUI/Native/NativeTheme.swift` and its `NativeTheme+*.swift` extensions.

## Direction
A dark-only, native macOS 26 media client: the window background is #1c1c1e, chrome is Liquid
Glass, and garnet #A3233B is kept to badges and progress; controls are neutral glass. The app should feel like a first-party Apple app, quick
and quiet. State changes are under 80 ms, and nothing glows. On 2026-10-23 the owner extended the
glass: every toolbar item and group, segmented control, menu, pop-up and the filmography controls use
real system Liquid Glass. That means content refracting beneath it, the lens selection and its
morphing animation, not a flat tint.

## System
- Type: the system font (SF Pro). Page title 22 semibold, section heading 15 semibold, body 13,
  label 12; toolbar item labels sit under 19 pt icons at 10.5 medium.
- Color: window `#1c1c1e`; text at 92 / 62 / 38 % white; garnet `#A3233B` only for count badges
  and progress; system controls take the neutral `controlTint`; selection is white (the lens, 15 %
  fills, white text); placeholder `#242428`; boxes 4.5 % white fill with an 8 % border.
- Spacing and layout: a 58 pt window bar, the 900 × 600 minimum window, and fluid layouts up to 4K.
  Grids add columns, rows clip at the trailing edge, and the search field takes up any spare bar width.
- Shape and depth:
  - Glass groups are 44 pt capsules with a 4 pt rim, holding items 76 pt wide (84 pt for
    libraries) with 4 pt between them, the icon over the label. Items narrow toward 64 pt when
    a narrow window needs the room.
  - The back/forward group is 36 pt high with 36 × 32 items.
  - The search field is 36 pt.
  - Buttons are 28 pt frosted glass capsules with a text label and an icon; the main action is
    brighter frost in semibold, never a colour. Playing an item from its artwork is a 46 pt glass
    text button ("Play", or "Resume" with the time left). Fields are 28 pt with an 8 pt radius,
    cards and boxes 12 pt radius, and the avatar is 32 pt.
  - Switches are 40 × 22 glass tracks whose knob is the raised lens: clear glass when off, solid
    white with a faint glow when on, swelling into a clear lens while pressed.
- Motion:
  - Hover and press respond in 80 ms or less.
  - Popovers use the system open animation.
  - The nav morph width animates over 240 ms with `cubic-bezier(.2,.8,.2,1)`: Libraries opens
    one item per library to its right inside the same glass group; Home, then back/forward, give
    up their place when the bar has no room. Choosing a library folds the row back with the lens
    riding to the Libraries item.
  - The selection lens slides between items with a short bounce (`lensAnimation`), and the item
    under it grows by 10 %.
  - Nothing else runs longer than 200 ms.

## Components
| Component | Code | Design file |
| --- | --- | --- |
| Window bar (nav group, search, actions, avatar) | `ApplicationShell.swift`, `Native/ShellToolbarLayout.swift`, `Native/ShellSearchField.swift`, `Native/ShellAvatarButton.swift` | `Chrome.dc.html` |
| Nav morph (Home · Libraries · Playlists) | `Native/LibrariesNavGroup.swift` | `01 Nav Morph.dc.html` |
| Glass groups, frost and selection lens | `Native/GlassGroupItem.swift`, `Native/GlassLens.swift`, `Native/ShellActionsGroup.swift`, `Native/HistoryGlassControl.swift` | `Chrome.dc.html` |
| Media card | `Native/NativeMediaCard.swift`, `Native/NativeCardRow.swift` | `Card.dc.html` |
| Menus and pop-ups | `Native/GlassButtonStyle.swift` | `Menu.dc.html` |
| Segmented controls | `Native/GlassSegmentedPicker.swift` | `02 Library Grid.dc.html`, `07 Person.dc.html`, `12 Login.dc.html` |
| Settings pane | `SettingsComponents.swift`, `SettingsSidebar.swift` | `SettingsPane.dc.html` |
| Toasts | `Toasts/ToastStack.swift` | `14 Errors and Toasts.dc.html` |

## Screens
| Screen | Code or route | Design file |
| --- | --- | --- |
| Home | `HomeView.swift` | `00 Overview.dc.html` |
| Library grid | `LibraryView.swift`, `LibraryView+Toolbar.swift`, `LibraryLetterRail.swift` | `02 Library Grid.dc.html` |
| See more | `SectionGridView.swift` | `03 See More.dc.html` |
| Search | `SearchView.swift` | `04 Search.dc.html` |
| Advanced search | `AdvancedSearchView.swift`, `AdvancedSearchFilterPanel.swift` | `05 Advanced Search.dc.html` |
| Person | `Person/PersonView.swift` | `07 Person.dc.html` |
| Downloads | `DownloadsView.swift` | `08 Downloads.dc.html` |
| SyncPlay | `SyncPlayPanel.swift` | `09 SyncPlay.dc.html` |
| Settings | `SettingsSidebar.swift` and the `Settings*Section.swift` files | `10 Settings.dc.html` |
| Profile | `ProfileView.swift` | `11 Profile Menu.dc.html` |
| Sign in | `AddServerSheet.swift` | `12 Login.dc.html` |
| Player | `PlayerOsdChrome.swift`, `PlayerTransportBar.swift` | `13 Player.dc.html` |
| Errors, offline | `Offline/ServerUnreachableView.swift`, `Offline/OfflineBanner.swift` | `14 Errors and Toasts.dc.html` |

## Glass
- Every glass shape is lightly frosted: the thinnest system material at 55 % under regular glass
  (`frostedGlass`).
- The selection is a raised lens lying on the group: a 13 % white capsule with a lit rim, a
  specular highlight over its top half and a drop shadow that stays clear of the lens. It is 3 pt
  wider and 2 pt taller than its item in the bar (3 pt on every side in segmented controls), and it
  shows the group's own surface, never the content behind the group (`GlassLens.swift`).
- Segmented controls are 34 pt with a 5 pt rim, 14 pt padding per segment and 4 pt between
  segments; menus and pop-ups are 28 pt frosted capsules.

## Rules
- No red on controls: garnet marks counts and progress only.
- Glass belongs to controls and chrome, never to content. Pages run under the window bar: they
  start below it and scroll beneath it, so posters and backdrops refract through the glass.
- No content outside its button or group boundary, and no boundary outside its content.
- Over video, clear Liquid Glass groups with a light 16 % shade (flyouts and panels 42 %) over a
  shade rising from the bottom of the picture, white text at 70–88 % with a soft shadow, no accent
  fills. Glass draws in layers, never as a child view over the mpv surface (AGENTS.md §4).
- The window bar's popovers (Queue, SyncPlay) open under their item, which takes the lens.
- Card hover shows ✓ and ⋯ instantly, with no fade, plus the play button (owner decision 2026-10-22).
- Esc closes the innermost layer, and every popover returns focus to its button.

## Changes
Newest first.

- 2026-11-06 — Player glass, glass switches, the play button, no red on controls. The owner
  picked from the player-glass proposal: P-B for the player (clear glass
  groups over a bottom shade, with audio output before volume so the volume slider opens to the
  right), T-B for switches (the knob lights up), and B-C for the play button over artwork (a glass
  text button). The detail panel lost its Play button (the video has one) and its actions became
  text buttons with icons. Garnet left every button, selection and switch. Queue moved from a
  sheet into a popover under its item, and Libraries now opens to the right inside its group.

- 2026-11-06 — Liquid Glass bar and controls. The restyle in PR 21 had put system toolbar items on
  a solid window: nothing passed under the glass, the selection was a flat grey pill, and the
  design's 44 pt icon-over-label groups had shrunk to icon-only items. Pages now scroll under the
  bar, the groups and controls are frosted glass at the design's sizes with more room per item,
  and the selection is the raised lens. The proposal came
  with recordings of the prototype the owner approved after five rounds (more padding, a larger
  then smaller and more raised lens, a little more frost, the lens lying on the group).
