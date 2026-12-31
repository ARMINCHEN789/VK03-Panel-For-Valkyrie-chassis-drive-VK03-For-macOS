# VK03 Panel

![VK03 case display, live screen (1.3.3, Audirvana Studio playing)](screenshots/live-audirvana.png)

[Upstream repository](https://github.com/Archibald-Lewis/vk03-panel) · [Original releases](https://github.com/Archibald-Lewis/vk03-panel/releases) · [Gitee](https://gitee.com/archibald-lewis/vk03-panel-macos) · [Companion patch](https://github.com/Archibald-Lewis/stats-hackintosh-patches) · [中文](README.md)

Turn the USB touch display in the Valkyrie VK03 PC case into a macOS monitoring and control panel: live CPU / memory / GPU readings, now-playing info, volume and playback controls, plus touch-accessible hardware and power pages.

## About this fork

> **This is a personal modification for my own computer, not an official release.**
> Everything is built on [Archibald-Lewis/vk03-panel](https://github.com/Archibald-Lewis/vk03-panel). The changes here exist only to make **my own machine** work well: an Intel i5-14600KF / 48 GB DDR5 / RX 6900 XT spoofed as W6900X Hackintosh running macOS 26 Tahoe, with a local FLAC library played by Audirvana Studio. The UI, metrics source and player integration were tuned for this exact setup, **have not been tested on other configurations and are not guaranteed to work elsewhere**. For the official, verified build use the [upstream Releases page](https://github.com/Archibald-Lewis/vk03-panel/releases).

### The original author

[Archibald-Lewis](https://github.com/Archibald-Lewis) created [vk03-panel](https://github.com/Archibald-Lewis/vk03-panel) (MIT; also a [Gitee mirror](https://gitee.com/archibald-lewis/vk03-panel-macos) and the [companion Stats patch](https://github.com/Archibald-Lewis/stats-hackintosh-patches)). The upstream author did almost all of the hard work: reverse-engineering the USB display transport and MS912C initialization with EDID / panel checks, USB and HID touch input with reconnection, the native Swift / AppKit menu-bar app with Now Playing, volume and hold-to-lock, the Stats feed contract, the complete .NET / WPF Windows build, and the build scripts, icons, documentation and MIT license.

**This branch leaves the upstream display and touch core untouched** and only adds:

| Version | Change |
|---|---|
| 1.3.0 | Redesigned light/dark UI and icon; touch hardware and power pages; a user-space metrics exporter that needs no patched Stats |
| 1.3.1 | Direct Audirvana Studio integration (track / cover art / transport); redesigned media card |
| 1.3.2 | CJK metadata fix after reboot; UPnP-based Audirvana software volume control; authorization recovery |
| 1.3.3 | Two switchable themes (Tech Blue / Hand-drawn Starry Sky); no longer auto-launches Audirvana Studio |

Full credit: [ACKNOWLEDGEMENTS.md](ACKNOWLEDGEMENTS.md) · [CHANGELOG.md](CHANGELOG.md). Upstream code is MIT-licensed and its copyright remains with the original author.

### Screenshots

| Dark dashboard | Light dashboard |
|---|---|
| ![Dark dashboard](assets/demo-dark.png) | ![Light dashboard](assets/demo-light.png) |
| Hardware page | Power page |
| ![Hardware page](screenshots/hardware-dark.png) | ![Power page](screenshots/power-dark.png) |

<p align="center"><img src="screenshots/app-icon.png" width="160" alt="App icon"><br><sub>App icon</sub></p>

The four dashboard images are rendered from synthetic values; the top image is the real panel.

## Choose a platform

| Platform | Source and instructions | Build |
|---|---|---|
| Windows 11 | [Windows version](windows/README.en.md), .NET / WPF | Run `./build.ps1` from `windows/` |
| macOS 26 | Below, Swift / AppKit | Run `bash build.sh` from the repository root |

The Windows build has been tested on Ryzen 7 9700X + RTX 5070 / MCVKC03 hardware. It uses raw USB touch input for volume, playback and hold-to-lock. The hardware overview follows the Windows 11 Task Manager performance layout.

![Windows dark appearance, synthetic demo data](windows/assets/demo-win11-dark.png)

## Themes (since 1.3.3; animated theme since 1.3.4)

Three built-in themes, all following the system light/dark appearance. The choice is saved locally and survives restarts; switching is desktop-only so accidental panel taps cannot change it.

| Theme | Style | Dark | Light |
|---|---|---|---|
| **Tech Blue** `tech` (default) | Original deep-blue glass cards, blue highlights and live load sparklines | ![Tech Blue dark](screenshots/theme-tech-dark.png) | ![Tech Blue light](screenshots/theme-tech-light.png) |
| **Hand-drawn Starry Sky** `sketch` | Van Gogh-inspired starry sky backdrop (separate dark/light 960×360 plates), paper tags, hand-drawn double outlines, handwritten font and golden star accents | ![Sketch dark](screenshots/theme-sketch-dark.png) | ![Sketch light](screenshots/theme-sketch-light.png) |
| **Nebula Motion** `nebula` | ROG animated theme 1: 109-frame starry light-flow GIF under the hand-drawn UI; 5 fps | ![Nebula dark](screenshots/theme-nebula-handdrawn-dark.gif) | ![Nebula light](screenshots/theme-nebula-handdrawn-light.png) |
| **ROG Crimson** `rog` | ROG animated theme 2: 90-frame metallic ROG logo / crimson flame GIF under the same hand-drawn UI; 5 fps | ![ROG Crimson dark](screenshots/theme-rog-night.gif) | ![ROG Crimson light](screenshots/theme-rog-day.gif) |
| **ROG Pulse** `pulse` | ROG animated theme 3: 43-frame red glowing circuit-pulse GIF under the same hand-drawn UI; 5 fps | ![ROG Pulse dark](screenshots/theme-pulse-night.gif) | ![ROG Pulse light](screenshots/theme-pulse-day.gif) |
| **ROG Silver** `silver` | ROG animated theme 4: 102-frame silver metallic ROG logo / violet AURA lighting GIF under the same hand-drawn UI; 5 fps | ![ROG Silver dark](screenshots/theme-silver-night.gif) | ![ROG Silver light](screenshots/theme-silver-day.gif) |
| **ROG Eye** `eye` | ROG animated theme 5: 72-frame / 6 s seamless loop with subtle ROG logo breathing and starlight streaming out of its brightest highlights, under the same hand-drawn UI; 5 fps | ![ROG Eye dark](screenshots/theme-eye-night.gif) | ![ROG Eye light](screenshots/theme-eye-day.gif) |

Switch via the menu-bar display icon → "副屏主题" ("Panel Theme") / "副屏外观" ("Panel Appearance"), or the pickers at the top of the settings window. Since 1.3.4, appearance can be set independently of macOS to Follow System / daylight / starry night modes and is saved locally. See [docs/THEMES.md](docs/THEMES.md). All previews use synthetic data only.

## macOS version

[中文](README.md) · [Build](docs/BUILD.md) · [Metrics format](docs/METRICS.md) · [Third-party notices](THIRD_PARTY_NOTICES.md)

See CPU temperature and frequency, memory use, GPU load and Now Playing information. Use the touchscreen for volume, mute, playback and a press-and-hold screen lock. The interface follows the system appearance and runs from the menu bar.

## Prebuilt app

This branch's 1.3.3 build: [Releases](https://github.com/ARMINCHEN789/VK03-Panel-For-Valkyrie-chassis-drive-VK03-For-macOS/releases). **Official upstream builds: [original Releases](https://github.com/Archibald-Lewis/vk03-panel/releases/latest)** · [Installation, signing and compatibility](docs/INSTALL.md)

x86_64, verified only on my own Intel i5-14600KF + RX 6900 XT (spoofed as W6900X) Hackintosh. Ad-hoc signed and not notarized; other configurations are unverified.

## Hardware and status

The upstream project was tested on an AMD Ryzen 7 9700X (8 cores / 16 threads), GeForce RTX 5070, 32 GB RAM Hackintosh running macOS 26 Tahoe. **This branch (1.3.3) has only been verified on my own Intel i5-14600KF + 48 GB DDR5 + RX 6900 XT (spoofed as W6900X), macOS 26.7.3 machine**; other setups are untested. Display USB `345f:9132`, MS912C controller, `MCVKC03` panel, native `360 × 960` resolution, touch device `374a:a401`. The verified installation uses 90° landscape orientation. Other touch orientations and Apple Silicon are unverified.

This app sends a monitoring dashboard to the display. It does not create an extended macOS desktop. Similar-looking displays may have different controllers; the app checks the chip, EDID and panel model before initializing.

## Build

Use macOS 26, Xcode or Command Line Tools with the macOS 26 SDK, Python 3, and libusb:

```bash
brew install libusb
bash build.sh
```

The output is `build/VK03 Panel.app`. The build creates the app and media helper from source without an installed app template. It does not install, launch or modify EFI. See [build details](docs/BUILD.md).

Hardware readings require the companion `stats-hackintosh-patches` package. Stock Stats does not export this feed. Missing or stale readings appear as dashes.

## Features

- Native Swift / AppKit dashboard with light and dark appearance.
- Hardware metrics exported by patched Stats, rather than a second sensor reader.
- Volume slider, mute, previous/next track, play/pause, and hold for 1.2 seconds to lock.
- Now Playing through MediaRemoteAdapter, with an Apple catalog artwork fallback.
- HID touch with a USB fallback, reconnect handling, and optional login startup.

## Limits and privacy

The UI is currently Chinese. Sensor coverage depends on Stats and the installed drivers. The artwork fallback can miss or return an incorrect match and does not repair the system's own Now Playing panel. MediaRemote is a private system interface and may change after an OS update.

A previous hardware build averaged approximately **1.6% of one CPU core and 118 MiB RSS**, including the media helper, in a 30-second background sample. Stats was excluded. This is a short measurement on one machine.

Metrics stay in the local user account. Artwork lookup sends artist and album names to Apple's search API and caches up to 32 matching images locally. The app has no telemetry server. [Local files and format](docs/METRICS.md)

The screenshots are rendered from synthetic values; no hardware, account or playback data is read. A Star helps other owners find the project. Hardware reports, touch-orientation fixes and English localization are welcome.

## Credits and license

**First and foremost, credit goes to the upstream author [Archibald-Lewis](https://github.com/Archibald-Lewis) and [vk03-panel](https://github.com/Archibald-Lewis/vk03-panel) ([original Releases](https://github.com/Archibald-Lewis/vk03-panel/releases)).** The USB display protocol, touch input, native macOS app, Windows build, build scripts, documentation and MIT license are all upstream work; this repository only adds incremental adaptations on top of it. See [ACKNOWLEDGEMENTS.md](ACKNOWLEDGEMENTS.md) for full credit and a change list.

The native panel code is MIT licensed. USB protocol research: [codehz/msdisplay](https://github.com/codehz/msdisplay). Metrics: [Stats](https://github.com/exelban/stats). Media integration: [MediaRemoteAdapter](https://github.com/ungive/mediaremote-adapter), BSD 3-Clause. USB library: [libusb](https://libusb.info/), LGPL-2.1-or-later. Third-party notices and licenses are preserved in this repository.
