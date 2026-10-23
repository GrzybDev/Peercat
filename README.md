<div align="center">

# Peercat

An app for Android, Windows and Linux that watches and controls Transmission and JDownloader 2.

[![CI](https://github.com/GrzybDev/Peercat/actions/workflows/ci.yml/badge.svg)](https://github.com/GrzybDev/Peercat/actions/workflows/ci.yml)
[![Licence: GPL-3.0-or-later](https://img.shields.io/badge/licence-GPL--3.0--or--later-blue)](LICENSE.md)
[![Platforms: Android, Windows, Linux](https://img.shields.io/badge/platforms-Android%20%7C%20Windows%20%7C%20Linux-informational)](https://github.com/GrzybDev/Peercat/releases)

</div>

## About

Peercat downloads nothing itself: the servers it controls run on the same computer, a NAS or a seedbox, and it works
through their remote interfaces. Server profiles, passwords and settings stay on the device. The builds from this
repository connect only to the servers they are given, to the local network when asked to search it, to My.JDownloader
for the servers reached through it and, when installed on Windows or run as an AppImage, to GitHub for updates, unless
that is switched off.

## Features

- A dashboard for all servers: speeds, active downloads, what needs attention and what finished since the last visit
- Transmission 3.00 and newer: sorting, combinable filters, and the files, peers, trackers and options of each torrent
- JDownloader 2 through My.JDownloader, a direct connection or its local API: packages, link grabber, premium accounts
- Captchas solved in the app
- The settings of both servers, among them speed limits and the schedule of the slow mode
- Magnet links, `.torrent` files, file-host links and link containers added by pasting, dropping, sharing or opening
- A review before adding, with a choice of server when more than one can take a link or file
- Several addresses per server, tried in turn, with commands held while a server is away
- Servers found in the local network
- Servers moved to a phone in an encrypted QR code
- HTTPS servers with a self-signed certificate, trusted by its pinned fingerprint
- Notifications about finished downloads, errors and captchas, with quiet hours
- Statistics with a speed chart
- Updates of the Windows installation and the AppImage, looked for once a day
- Sample data to try Peercat without a server
- English and Polish, light and dark themes
- Windows and Linux: a tray icon with speeds and a menu
- Windows and Linux: a dense table view
- Windows and Linux: start with the system
- Windows and Linux: files and folders opened through path mappings
- Windows and Linux: a global shortcut (not under Wayland)
- Windows: a compact window above the tray icon
- Android: links added from a scanned QR code
- Android: background checks for the notifications every 15 minutes or every hour
- Android: an optional live mode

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

[CONTRIBUTING.md](CONTRIBUTING.md) covers reporting issues, the tests and release builds, the code and commit rules
and pull requests.

## Licence

Peercat is free software under the [GNU General Public License, version 3 or later](LICENSE.md), with an
[additional permission](LICENSE-EXCEPTION.md) for the Google Play Libraries. The fonts, icons, libraries and programs
of other projects that the builds carry keep their own licences: [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)
lists them, and the app's list of licences adds the Dart packages and the Flutter engine.

"Peercat" and its logo are trademarks of Marek Grzyb; [branding/LICENSE.md](branding/LICENSE.md) sets out how the name,
the logo and the icon files may be used.

Peercat is an independent project, not affiliated with or endorsed by the Transmission project or AppWork GmbH, the
maker of JDownloader.
