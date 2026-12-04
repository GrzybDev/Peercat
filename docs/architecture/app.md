# App structure

The app is one widget tree over one Riverpod container: screens and controllers read the servers' sessions and send
commands back through them. `lib/main.dart` loads the preferences, which the first frame needs, creates the container
with the services started at launch as provider overrides, and runs the app; the runner's intake, the
[desktop](desktop.md) controller, notifications and Android's background work start after the first frame, or at once
when Peercat starts in the tray. `backgroundCheck` there is the entry point of [Android's checks](background.md) in an
engine of their own.

## Navigation and layouts

`lib/app/router.dart` declares every go_router route. Top destinations (`_top`) fade through, pages under one
(`_drill`) slide sideways, and the add flow rises over the page it came from. `AppShell` frames each page by the
window's width, never by the platform: under 800 logical pixels the phone layout with bottom navigation, up to 1279 a
rail of icons and two columns, from 1280 a rail with labels and a grid. `AppLayout.of(context)` rebuilds a widget only
when the window crosses a breakpoint. Colours, spacing and type come from `lib/app/theme`; durations go through
`motion(context, ...)`, zero under reduced motion, and while Peercat is hidden `TickerMode` stops every animation.

## State

Providers are plain Riverpod 3 declarations beside the code that uses them, with no code generation, service locator
or repository layer; a service started at launch is a provider that throws until `main` overrides it, as tests do.
`profilesProvider` holds the servers, `sessionProvider(id)` runs a `SessionNotifier` per server, and
`allSessionsProvider`, `totalsProvider` and `attentionProvider` combine them. A session polls as `AppVisibility` says:

| Peercat is | A session polls |
|---|---|
| in front | at the refresh setting: 2, 5 (default), 10 or 30 s |
| hidden in the tray | at the hidden refresh: 20 s (default), 1 min or never, with less data per poll |
| in the background on a phone | never, or every 30 s (60 s on a metered network) while live mode runs |

A client that tells of changes, as JDownloader's can, triggers a poll at once while Peercat is in front, and a poll
follows 600 ms after each command. Riverpod's automatic retry is off: the session alone decides when to reconnect
([Connections](connections.md)), as repeated refused sign-ins lock Transmission out. Unchanged items keep their
identity, so a `select` rebuilds only what changed. Providers that only widgets listen to pause while those widgets are
hidden, so `main` listens to `allSessionsProvider` to keep the sessions running for the tray and notifications.

## Adding links and files

What the system hands over becomes an `IntakeItem` in `intakeProvider`: launch arguments, later launches and what
Android apps open or share, whose files `MainActivity` copies into the cache at once, as the grant to read them ends
with the activity. `IntakeListener` turns them into groups, drops the kinds switched off in the settings and calls
`openIntake`, as `DropZone` does for desktop drops; pasted text, picked files, QR codes and a link offered from the
clipboard open the add page too. `parseText` makes each magnet link, info hash and `.torrent` address a group and the
other web links one package. A group goes to the server set for its kind, else the first that takes it; from the
system, Peercat asks when several take it and none is set. The review (`AddReview`) sets the server, folder, labels
and start; the `addRightAway` setting skips it unless a group fails or is already there.

## Storage and texts

Settings, profiles, the last visit, folders and searches used, and what was last seen of each server live in shared
preferences, mostly as JSON, read once through `SharedPreferencesWithCache`; a new key joins its allow list,
`PreferenceKeys.all`. `AppSettings.fromJson` keeps the default of any missing or unknown value, so a new setting needs
its field and its entries in `fromJson`, `toJson` and `copyWith`. `SecretStore` keeps passwords and My.JDownloader
secrets in the system's secure storage, one call at a time, as concurrent writes can lose data on Windows; without
one, as on a Linux desktop with no Secret Service, they stay in memory. Android backups are off, since a restored
backup cannot unwrap the Keystore's keys. Texts live only in `lib/l10n/app_en.arb`, the base, and `app_pl.arb`, read
through `AppLocalizations.of(context)` or, outside widgets, `stringsProvider`; `Formats` (`lib/core/format.dart`)
formats sizes, speeds and dates. [Translating](../translating.md) covers adding a language.

## Adding a screen

A page lives in its feature's folder and gets its route in `lib/app/router.dart`: `_top` and an entry in
`Destination` (`lib/app/shell.dart`) for a destination, `_drill` for a page under one, and its path in `_fullScreen`
when it covers the bottom navigation on a phone. It reads server data through the session providers with `select`,
sends commands through `sessionProvider(id).notifier`, and offers only what the server's capabilities allow; a
command always names its items, as Transmission applies one without ids to every torrent. Tests start the whole app
with `pumpPeercat` (`test/support/app_harness.dart`) and a `FakeClient`.

Code: `lib/main.dart`, `lib/app/`, `lib/features/`, `lib/data/`, `lib/core/`, `lib/l10n/`.
