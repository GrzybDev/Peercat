# Architecture

Peercat watches and controls download programs that run elsewhere: Transmission and JDownloader 2 on a NAS, a seedbox
or the same computer. It lists every server's transfers together, takes links and files from other apps, and tells in
notifications what finished, failed or waits for a person. One Flutter code base serves Android, Windows and Linux.

Four requirements shape most of the design:

1. Never block the UI. Requests to servers and reads of received files are asynchronous, and slow computation, such
   as the key derivation of a server transfer or an update download, runs in `Isolate.run`.
2. Nothing runs while hidden unless it has to. One value, whether Peercat is in front (`AppVisibility`), sets every
   poll, timer and animation; in the background a phone stops polling unless live mode runs.
3. The protocols are plain Dart. `lib/domain` and `lib/clients` import no Flutter and no plugin, and their tests replay
   recorded server responses.
4. Two builds from one tree. Every committed file builds the FOSS app; the Google Play build differs only in the
   package that places ads and in its Android flavor.

## Overview

```mermaid
flowchart LR
    subgraph Dart["Peercat (Dart)"]
        Store[("Preferences,<br/>secure storage")] --> Sessions["Sessions<br/>one per server"]
        Sessions <--> Clients["Clients"]
        Sessions --> Screens["Screens"]
        Sessions --> Watchers["Notifications, tray,<br/>live mode"]
    end
    Clients <--> Servers(("Transmission,<br/>JDownloader 2"))
    Runner["Platform runner<br/>Kotlin, C++"] <-- channels, plugins --> Dart
```

A session per server creates the server's client, connects, polls and publishes its state; screens, the tray,
notifications and live mode read those states and send commands back through it. The runners hand over links and
files, host the window and run Android's background work, reached through channels and plugins in `lib/platform`.

| Page | Covers |
|---|---|
| [App structure](app.md) | features, state, navigation, layouts and storage |
| [Clients](clients.md) | the Transmission and JDownloader clients |
| [Connections](connections.md) | what Peercat connects to and why |
| [Background and notifications](background.md) | checks on Android, live mode, notifications, what needs attention |
| [Desktop](desktop.md) | tray, window, shortcuts, autostart, path mappings, updates |
| [Variants](variants.md) | the FOSS and Google Play builds |

## Folders, packages and the dependency rule

| Folder | Role |
|---|---|
| `lib/app` | the root widget, navigation, the phone and desktop frames, the theme and shared widgets |
| `lib/core` | sizes, speeds, times and dates formatted in the user's language |
| `lib/data` | what stays on the device: settings, server profiles, secrets, what was last seen of each server |
| `lib/domain` | the model every client maps to: profiles, items, states, capabilities, commands, add requests |
| `lib/clients` | one `DownloadClient` per program, the sample data, `.torrent` parsing, the search of the network |
| `lib/features` | one folder per feature with its providers, pages and widgets |
| `lib/platform` | Peercat's own small services around each plugin and runner channel, desktop and mobile apart |
| `lib/l10n` | the ARB files; Flutter generates the localisation classes from them in every build |
| `packages/ads_none` | `peercat_ads` of the FOSS build: the places for ads, empty |
| `packages/ads_admob` | `peercat_ads` of the Google Play build, filled from Google AdMob |
| `tool` | the scripts behind the build checks: variants, platform texts, licences, APK contents, sizes |
| `android` | the Android runner in Kotlin: intake, background checks, live mode, the QR scanner |
| `windows`, `linux` | the desktop runners in C++ |

Imports point one way. `lib/domain` imports nothing of Peercat's and `lib/clients` only `lib/domain`; neither imports
Flutter. `lib/core`, `lib/data` and `lib/platform` never import `lib/features` or `lib/app`. Features take the theme
and shared widgets from `lib/app`, whose router in turn imports their pages. Only `lib/app` and the dashboard,
statistics and settings pages import `peercat_ads`.

These import rules are conventions: the `very_good_analysis` lints that `flutter analyze` applies do not check import
direction, and no test does. CI enforces only the boundary between the builds: `dart run tool/variant.dart check`
keeps the Google Play packages out of the FOSS lock file and lets only the dashboard and statistics pages place an ad
([Variants](variants.md) lists the other checks).

## Terms

- **Server**: a download program the user added (`ServerProfile`); its secrets live in secure storage under its id.
- **Session**: the live connection to one server (`sessionProvider(id)`): its phase, items, numbers and questions.
- **Item**: one transfer, a torrent or a JDownloader package (`DownloadItem`), named across servers by an `ItemId`.
- **Capability**: something a connected server can do; screens offer only that, for several items only what all can.
- **Attention**: what waits for a person: captchas, questions and items stopped by an error.
