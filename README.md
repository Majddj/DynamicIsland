<div align="center">
  <img src="Docs/logo.png" width="128" alt="Dynamic Island logo">
  <h1>Dynamic Island for macOS</h1>
  <p>A music-aware notch companion with system HUDs, widgets, and a lock-screen player.</p>
</div>

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-111827?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)

## Preview

<div align="center">
  <img src="Docs/screenshots/06-lock-screen-lyrics-a.png" alt="Lock screen player and synchronized lyrics" width="49%">
  &nbsp;
  <img src="Docs/screenshots/07-lock-screen-lyrics-b.png" alt="Lock screen karaoke lyrics" width="49%">
</div>

## Features

### Music

- Dynamic Island-style expanded player with artwork, title, artist, elapsed time, and remaining time.
- Play/pause, previous, next, and direct timeline seeking.
- Live synchronized lyrics with smoothly scrolling captions in the expanded player: the active line stays centered and neighboring lines are softly blurred. Floating captions keep the karaoke-style highlight.
- Lock-screen music card with artwork and playback controls.
- Favorite-track controls for supported players.
- Switchable pinned top tab: Overview, Player, Calendar, or Shelf.

### System HUDs

- Custom volume and mute controls.
- Custom brightness HUD for hardware brightness keys, not ambient brightness changes.
- Battery, charging, Bluetooth, and Focus indicators.
- Native volume HUD suppression for hardware events received by the active event tap. If macOS does not deliver those events, its HUD remains available without a second app overlay.

### Widgets and appearance

- Calendar events and upcoming meetings.
- Local weather and location-aware conditions.
- Drag-and-drop Shelf for files.
- Liquid Glass, Custom Aura, iPhone Black, and notch-outline appearance options.
- Hover expansion, compact media display, Duo Mode, and launch-at-login support.

### Build and packaging

- Native Swift 6 / SwiftUI application for macOS 15+.
- Custom `.icns` app icon support for local builds and DMG packaging.

## Download

Download the latest macOS disk image from [GitHub Releases](https://github.com/Majddj/DynamicIsland/releases):

1. Open `DynamicIsland.dmg`.
2. Drag `DynamicIsland.app` into `Applications`.
3. Open it from Applications.
4. If macOS blocks the app, open **System Settings → Privacy & Security** and choose **Open Anyway**.

## Requirements

- macOS 15 or later
- Apple Silicon build (arm64)
- Xcode Command Line Tools with Swift 6 for source builds

## Build and run

```sh
swift build -c release
./Scripts/build_app.sh
open DynamicIsland.app
```

To package a disk image:

```sh
./Scripts/build_dmg.sh
```

To use a custom square PNG/JPEG app icon:

```sh
./Scripts/build_dmg.sh /path/to/icon.png
```

The generated `DynamicIsland.app` and `DynamicIsland.dmg` are local build outputs and are intentionally excluded from this repository.

## Permissions

Some optional features require macOS permissions:

- **Accessibility** — system media-key interception and supported player controls.
- **Calendar** — calendar widget.
- **Location** — local weather.
- **Bluetooth** — headphone connection HUDs.
- **Screen & System Audio Recording** — live audio visualization.
- **Automation** — Apple Music integration.

You can grant or revoke permissions in **System Settings → Privacy & Security**. Features without permission may be unavailable.

## Lyrics and network

When Captions are enabled, track title and artist are sent over HTTPS to [LRCLIB](https://lrclib.net) to look up lyrics. Successful results are cached in memory so the lyrics badge can reappear when you return to a track, even with Captions off. No new lyrics requests start while Captions are off. Weather uses Apple's location/weather services when enabled. No app account is required.

## Project layout

```text
Sources/DynamicIsland/
  App/       App entry point and settings
  Models/    State and view model
  Services/  Media, lyrics, HUD, calendar, weather, and shelf services
  Views/     SwiftUI interface
  Window/    Notch shape and window management
Resources/   App icon and Info.plist
Scripts/     App and DMG build scripts
```

## License

No license has been assigned yet. All rights reserved unless the repository owner adds a license.
