# Changelog

> 本仓库是 [Archibald-Lewis/vk03-panel](https://github.com/Archibald-Lewis/vk03-panel)（[Releases](https://github.com/Archibald-Lewis/vk03-panel/releases)）的 fork；以下 1.3.x 条目均为本分支在上游之上的增量改动，上游历史见原仓库。致谢见 [ACKNOWLEDGEMENTS.md](ACKNOWLEDGEMENTS.md)。

## 1.3.3 — switchable themes and no auto-launch of Audirvana Studio

- Add two switchable, persistent panel themes that both follow the system light/dark appearance: **Tech Blue** (`tech`, the original glass-card look, default) and **Hand-drawn Starry Sky** (`sketch`, Van Gogh-inspired starry sky plates with paper tags, hand-drawn double outlines, handwritten font and golden accents). Switching is desktop-only (menu-bar "副屏主题" or the settings window theme picker) so physical panel taps cannot trigger it. See `docs/THEMES.md` and `screenshots/theme-*.png`.
- Never auto-launch Audirvana Studio: sending an AppleEvent to a stopped app made macOS start it at login and whenever the panel opened. All AppleScript reads and transport commands are now gated on `NSRunningApplication.runningApplications(withBundleIdentifier:)`, startup authorization only runs if the player is already active, and `NSWorkspace` launch/terminate observers load playback after the user opens the player and clear stale metadata when it quits.
- The "连接 Audirvana Studio…" menu item shows a notice instead of launching the player when it is stopped; reduce the authorization retry interval to 4 s for faster recovery once the player is running.
- Sync the version string rendered on the panel with the app version (v1.3.3).
- Version 1.3.3 (build 8). Verified with Audirvana Studio 3.4.0 on macOS Tahoe 26.7.3, Intel Core i5-14600KF, RX 6900 XT spoofed as W6900X.

## 1.3.2 — reboot-proof media text and Audirvana volume control

- Fix garbled Chinese titles after a reboot: launchd starts the login agent without a UTF-8 locale, so `lsof -Fn` escapes every non-ASCII byte as a literal `\xNN` string. Force `LANG` / `LC_ALL` on the child process and decode any remaining byte escapes back to UTF-8. The file fallback also reads duration from ffprobe and splits whole-disc tags into artist / album.
- Make the volume keys control Audirvana Studio. On this machine the DAC exposes no hardware volume (`output volume: missing value`) and Audirvana uses software gain, so CoreAudio writes were silently ignored. New `src/AudirvanaUPnP.swift` discovers the player's local UPnP MediaRenderer port from lsof and calls RenderingControl `GetVolume` / `SetVolume` / `GetMute` / `SetMute` over plain local HTTP — no Automation, Accessibility or pairing needed. The volume bar now reads the real percentage and the slider sets an absolute level.
- Extend `VKSendMediaKey` with `NX_KEYTYPE_MUTE` / `SOUND_UP` / `SOUND_DOWN` as a secondary nudge and permission-free fallback; allow local HTTP via `NSAppTransportSecurity`.
- Recover from a failed Automation authorization at login with a low-frequency retry instead of staying on the file fallback forever. A rejected direct control call no longer adds a 2 s delay to every tap.
- Version 1.3.2 (build 7). Verified with Audirvana Studio 3.4.0 on macOS Tahoe 26.7.3, Intel Core i5-14600KF, RX 6900 XT spoofed as W6900X.

## 1.3.1 — Audirvana Studio direct control and playback UI

- Add a direct Audirvana Studio bridge using its AppleScript dictionary: current title, artist, album, duration, play position and player state. Audirvana does not publish Now Playing metadata, so the old MediaRemote feed always stayed empty.
- Wire the transport buttons to `previous track` / `playpause` / `next track`; real system media keys (`NX_KEYTYPE_*`) are the permission-free fallback and MediaRemote remains a last resort for other players.
- Read album art from Audirvana's own library database (`ALBUMS.frontcover_image_id` → `IMAGES.data`), with a same-folder image fallback. This lives in the user's Application Support folder, needs no removable-volume permission and follows every album change.
- Redesign the media card: source label, title, artist, album, progress bar, elapsed / total time; the play button reflects the current play state.
- Declare Apple Events and removable-volume usage in Info.plist, request Automation once at launch, and add a "连接 Audirvana Studio…" menu item to retry. An unauthorized fallback reads the playing file via `lsof` / `ffprobe` so the card still shows what is playing.
- Auto-split whole-disc tags such as "群星 - 绝对发烧 14" into a readable artist / album pair.
- Version 1.3.1 (build 6). Verified with Audirvana Studio 3.4.0 on macOS Tahoe 26.7.3, Intel Core i5-14600KF, RX 6900 XT spoofed as W6900X.

## 1.3.0 — modern themes, hardware page, touch power controls and built-in metrics feed

- Deep, modern light/dark appearances that follow the system, with tinted glass cards, icon capsules and live sparklines.
- New touch-accessible hardware page: CPU, memory and full GPU telemetry (clocks, temperature, power, fan, VRAM) plus macOS / machine / bootloader details.
- New power page: hold-to-confirm sleep, restart and shut down through System Events, with a cancel target and progress feedback.
- Bundle a user-space metrics exporter (`tools/VK03MetricsExporter.swift`) that writes the Stats feed contract from mach, sysctl, AppleSMC, Intel Power Gadget and IOAccelerator readers; an in-app watchdog starts it automatically. No kext, no root, no EFI / OpenCore changes.
- Redraw the app icon as a dark glass instrument tile; show the version on the panel.
- Version 1.3.0 (build 5). Verified on macOS Tahoe 26.7.3, Intel Core i5-14600KF, RX 6900 XT spoofed as W6900X.


## 2026-11-02 — Native theme controls and desktop-only theme selection

- Redraw Nebula as two precision instruments with metal bezels, calibrated scales, segmented memory and physical transport keys.
- Redraw Cartoon Sketch with toy needle gauges, taped notes, a flower play key, hand-inked buttons and pencil volume fill.
- Redraw Anime with a vinyl sleeve, cut-paper player, slanted keys, telemetry ribbons and a dedicated character frame.
- Use live geometry for gauges, controls and pressed-state displacement; keep the generated illustrations as supporting artwork.
- Remove theme switching from every physical-screen layout, including hidden Windows/macOS clock targets; keep direct theme selection in desktop settings and the tray.
- Remove the cycling action, callback and registry helper; add regression checks for the former touch targets and direct selection of all six themes.
- Verify 88 tests, dark/light appearances, six settings thumbnails, long-text and pressed/muted states.

## 2026-11-02 — Illustrated themes and Nebula redesign

- Redesign Nebula with a generated deep-space plate, a single teal instrument palette, and one media rail.
- Add Cartoon Sketch with an original headphone cat, crayon paper artwork, deterministic hand-drawn frames, and separate dark/light artwork.
- Add Anime with an original adult headphone character, a music-first layout, and CPU / memory / GPU summaries.
- Register all six themes in settings, tray selection, theme cycling, CLI help and build previews.
- Embed the generated artwork and cache detached frozen pixels at panel resolution; no runtime image-generation service is required.
- Document the built-in GPT Image prompts alongside the production assets.
- Verify 85 tests, six settings thumbnails, dark/light and pressed states, all rotation encoders, and real-panel Nebula output.

## 2026-11-02 — Simplify settings and refine immersive playback

- Remove frame counters and render timings from the settings sidebar and display preview; retain connection and error information.
- Remove the Immersive theme-switch control and its touch target; theme selection remains available in settings and the tray.
- Enlarge artwork, soften its cached background, replace gold decoration with neutral controls, and allow two title lines.
- Hide an unavailable timeline and show volume numbers only during interaction.
- Verify the existing 72 tests and offline renders of dark/light, long-title, missing-artwork and settings layouts.

## 2026-11-01 — Instrument and immersive playback themes

- Add Nebula instruments and a cover-led Immersive now-playing theme, including dark and light appearances.
- Add touch theme cycling, recent load peaks and timeline seeking when the media player supports it.
- Add configurable idle NetEase playlist playback while preserving existing media-session priority.
- Store only a numeric playlist ID locally and debounce repeated client startup requests.
- Verify 72 unit and rendering tests, the installed NetEase 3.1 protocol parser, and physical playlist startup / playback.
- Detach decoded album-art pixels from their loader-thread decoder before sharing them with rendering threads; cover the real-image cross-thread regression.


## 2026-11-01 — Windows theme and sampling update

- Redesign the Windows app macOS theme around Control Center-style translucent modules, capsule volume controls and monochrome playback buttons.
- Sample hardware metrics on a monotonic schedule independently of touch, volume and lock-progress redraws.
- Keep all three history graphs at the configured 1 or 2 Hz cadence, including while holding the lock button.
- Add regression tests for rapid redraws, refresh-rate changes, sensor failures and touch targets in both themes (37 tests passing).


## 2026-11-01 — Windows support

- Add the Windows .NET / WPF implementation under `windows/`, preserving the macOS source layout.
- Keep idle USB touch reads connected instead of reconnecting on timeout; fix a duplicate handle close.
- Add a Task Manager-style hardware overview, a centered clock sidebar and media / volume controls.
- Verify 29 unit tests, source builds and publishing on Windows; verify touch input on the physical panel.
- Rename the GitHub repository to `vk03-panel` to cover both platforms.


## 1.2.0 — source release

- Native monitoring panel and touch controls for the verified VK03 / MCVKC03 hardware.
- Larger touch targets, USB touch fallback and reconnect support.
- Now Playing artwork fallback and optional login startup.
- Source-only build that creates its own app bundle and media helper.
- Synthetic light/dark previews, dependency notices and build documentation.

The source-only release has not replaced the installed hardware-tested app. The refreshed build was compiled and smoke-tested locally; physical display regression remains unverified.
