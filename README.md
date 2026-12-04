<div align="center">

<img src="branding/logo-256.png" alt="" width="96" height="96">

# Peercat

An app for Android, Windows and Linux that watches and controls Transmission and JDownloader 2.

[![CI](https://github.com/GrzybDev/Peercat/actions/workflows/ci.yml/badge.svg)](https://github.com/GrzybDev/Peercat/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/GrzybDev/Peercat)](https://github.com/GrzybDev/Peercat/releases/latest)
[![Licence: GPL-3.0-or-later](https://img.shields.io/badge/licence-GPL--3.0--or--later-blue)](LICENSE.md)
[![Platforms: Android, Windows, Linux](https://img.shields.io/badge/platforms-Android%20%7C%20Windows%20%7C%20Linux-informational)](https://github.com/GrzybDev/Peercat/releases/latest)

</div>

## About

Peercat downloads nothing itself: the servers it controls run on the same computer, a NAS or a seedbox, and it works
through their remote interfaces. Server profiles, passwords and settings stay on the device. Peercat connects only to
the servers it is given, to the local network when asked to search it, to My.JDownloader for the servers reached
through it and, when installed on Windows or run as an AppImage, to GitHub for updates, unless that is switched off.
The build from Google Play also shows ads from Google AdMob on the dashboard and the statistics; an optional rewarded
ad hides them for 24 hours. The builds on the releases page carry no ads. The
[privacy policy](https://grzyb.dev/peercat/privacy) has the details.

## Features

- A dashboard for all servers: speeds, active downloads, what needs attention and what finished since the last visit
- Transmission 3.00 and newer: sorting, combinable filters, and the files, peers, trackers and options of each torrent
- JDownloader 2 through My.JDownloader, a direct connection or its local API: packages, link grabber, premium accounts
- Captchas solved in the app
- The settings of both servers, among them speed limits and the schedule of the slow mode
- Magnet links, `.torrent` files, file-host links and link containers added by pasting, dropping, sharing or opening
- A review before adding, with a choice of server when more than one can take a link or file
- Several addresses per server, tried in turn, with commands held while a server is away
- Servers found in the local network, or moved to a phone in an encrypted QR code
- HTTPS servers with a self-signed certificate, trusted by its pinned fingerprint
- Notifications about finished downloads, errors and captchas, with quiet hours
- Statistics with a speed chart
- Sample data to try Peercat without a server
- English and Polish, light and dark themes

### Windows and Linux

- A tray icon with speeds and a menu, and on Windows a compact window above it
- A dense table view
- Start with the system
- Files and folders opened through path mappings
- A global shortcut (not under Wayland)
- Updates of the Windows installation and the AppImage (glibc 2.39 or newer), looked for once a day

### Android

- Links added from a scanned QR code
- Background checks for the notifications every 15 minutes or every hour, and an optional live mode

## Download

| System | Files |
|---|---|
| Android | [Google Play](https://play.google.com/store/apps/details?id=dev.grzyb.peercat), or the APK for the device's processor (`arm64-v8a` on most phones) from [the releases](https://github.com/GrzybDev/Peercat/releases/latest) |
| Windows, x64 | `Peercat-win-Setup.exe`, which installs Peercat and keeps it up to date, or `Peercat-win-Portable.zip` |
| Linux, x64 and arm64 | the AppImage or the `.tar.gz` bundle |

The Windows files are code-signed.

## Documentation

| Document | What it covers |
|---|---|
| [docs/architecture](docs/architecture/README.md) | how Peercat works: its parts, the clients, connections, background work, the desktop and the two builds |
| [docs/translating.md](docs/translating.md) | translating Peercat into another language |
| [docs/releasing.md](docs/releasing.md) | versions, the release workflows, code signing, Google Play and F-Droid |
| [CONTRIBUTING.md](CONTRIBUTING.md) | reporting issues, every build and test command, and the rules for code, commits and pull requests |

## Building from source

Peercat needs Flutter 3.47.7 and, for each platform:

- Windows: Visual Studio 2022 or 2026 with the "Desktop development with C++" workload.
- Linux: clang, CMake, Ninja, pkg-config and the GTK 3, X11, Xi, liblzma and libsecret development files; on Debian
  and Ubuntu:

  ```sh
  sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libx11-dev libxi-dev liblzma-dev libsecret-1-dev
  ```

- Android: the Android SDK with the NDK version that Flutter asks for, and JDK 17.

```sh
git clone https://github.com/GrzybDev/Peercat
cd Peercat
flutter pub get
flutter run -d windows     # or -d linux
flutter run --flavor foss  # on an Android device
```

## Contributing

Bug reports and pull requests are welcome; [CONTRIBUTING.md](CONTRIBUTING.md) explains how.

## Licence

Peercat is free software under the [GNU General Public License, version 3 or later](LICENSE.md), with an
[additional permission](LICENSE-EXCEPTION.md) for the Google Play Libraries. The fonts, icons, libraries and programs
of other projects that the builds carry keep their own licences: [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)
lists them, and the app's list of licences adds the Dart packages and the Flutter engine.

"Peercat" and its logo are trademarks of Marek Grzyb; [branding/LICENSE.md](branding/LICENSE.md) sets out how the name,
the logo and the icon files may be used.

Peercat is an independent project, not affiliated with or endorsed by the Transmission project or AppWork GmbH, the
maker of JDownloader.
