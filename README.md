<div align="center">
  <img src="Docs/logo.png" width="128" alt="Dynamic Island logo">
  <h1>Dynamic Island for macOS</h1>
  <p>A music-aware notch companion with system HUDs, widgets, and a lock-screen player.</p>
</div>

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-111827?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)

## Screenshots

<p>
  <img src="Docs/screenshots/02-player.png" width="49%" alt="Expanded music player">
  <img src="Docs/screenshots/04-lyrics.png" width="49%" alt="Floating player and synchronized lyrics">
</p>

<p>
  <img src="Docs/screenshots/06-lock-screen.png" width="49%" alt="Lock screen music player">
  <img src="Docs/screenshots/01-compact.png" width="49%" alt="Compact Dynamic Island">
</p>

<p align="center">
  <img src="Docs/screenshots/03-captions.png" width="72%" alt="Live synchronized captions">
</p>

## Features

- Dynamic Island-style player with artwork, playback controls, and seeking.
- Live lyrics and captions for supported tracks.
- Lock-screen music card.
- Custom volume, brightness, battery, Bluetooth, and Focus HUDs.
- Calendar, weather, and drag-and-drop shelf widgets.
- Appearance and behavior settings.

## Requirements

- macOS 15 or later
- Xcode Command Line Tools with Swift 6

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

When Captions are enabled, track title and artist are sent over HTTPS to [LRCLIB](https://lrclib.net) to look up lyrics. Weather uses Apple's location/weather services when enabled. No app account is required.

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
