# Background and notifications

Notifications come from the sessions the screens read: `NoticeController` compares each server's states as they
change and tells what happened. Android stops the sessions in the background, so periodic checks or live mode watch
there. Windows and Linux keep polling in the app hidden in the tray ([App structure](app.md#state)) and notify through
`flutter_local_notifications`: toasts under the app id `dev.grzyb.peercat` on Windows, the desktop's notification
service on Linux, whose notifications cannot start Peercat. Without such a service only the notifications are lost.

## Periodic checks on Android

`main` plans the checks at launch and whenever the settings or the servers change (`BackgroundChecks.plan`): every
15 minutes, the shortest period Android allows, or hourly, and none when the checks are off, no server tells about any
event or Android does not let Peercat notify. `BackgroundChecks.kt` hands the period to WorkManager as unique periodic
work that needs a network, replaced only when the period changes. WorkManager starts only once Peercat uses it, and
it puts back the jobs a force stop dropped only as it starts, so each launch with checks on touches it.

`CheckWorker` does nothing while live mode runs, checks in the engine of Peercat's screen when one is attached, and
otherwise starts a headless engine at `backgroundCheck` in `lib/main.dart`, with only the plugins a check uses and a
notification service that connects only when there is something to tell. A check (`BackgroundCheck.run`) fetches each
server with notifications once, leaving one that does not answer within 45 s for the next time, tells what changed,
stores what it saw and returns the next period: the user's while something is underway or waits for a person, hourly
otherwise. The worker waits five minutes at most, as WorkManager stops a worker after ten.

## Live mode

Live mode keeps Peercat's engine, with its sessions and notifications, running while the app is not in front, under a
lasting notification of the active items, what waits and the total speeds. `LiveController` wants it while the setting
is on (off by default), Android lets Peercat notify, and something is underway or waits for a person. It starts
`LiveService`, a `dataSync` foreground service, only while Peercat is in front, as Android refuses that start from
the background. The service stops when nothing is underway, when the setting goes off, or from its notification's Stop
button, which turns the setting off; Android ends a data sync after six hours a day. It takes no wake lock, so it
watches while the screen is on, with polls every 30 s, 60 s on a metered network. It holds the screen's engine in
`FlutterEngineCache`, where `MainActivity` finds it for a new screen, and destroys it on stop unless a screen holds it.

## What is told

Each server tells about the events chosen for it in the settings, all but `added` by default:

| Event | When | Android channel |
|---|---|---|
| `finished` | an item has all its data: done, finished or seeding | finished |
| `error` | an item enters the error state: a full disk, a file gone from its host, any other error | problems |
| `tracker` | a torrent's error comes from a tracker | problems |
| `captcha`, `dialog` | JDownloader waits for a captcha or asks a question | questions, high importance |
| `connection` | a server that answered before fails twice in a row, or answers again after that | connection, low |
| `added` | an item appears, also one added by another program | added, low |

Packages waiting in JDownloader's link grabber raise nothing until they start, and a click opens the page of what a
notification tells. In the quiet hours (off by default, 23:00 to 07:00) only captchas are told, and other events of
that time are dropped. Android asks for permission to notify when the first server is added and when live mode goes on.

## Repeats

Only changes count: an item that appears, becomes done or gets a problem, a new captcha or question. Each event has a
key of its kind, server, item and question; a key told once is not told again (the last 2,000 are kept), and the
notification id derives from it, so a repeat replaces the old notification. Events within 1.5 s form a batch, and with
grouped series on, several finished, added, error or tracker events in one make one notification. In front nothing is
shown, and those events count as told. What Peercat last saw of each server (`SeenItems`) is stored at most every 30 s,
whenever Peercat goes out of sight and after each check; a new engine compares each server's first answer with it, and
tells the changes one by one in a background check, or in one summary at a launch out of sight.

## What needs attention

`attentionProvider` lists what waits for a person on every server: the captchas and questions the servers report,
then the items in the error state, sorted by `problemOf` into a full disk (found in the error text), a file gone from
its host, a tracker error and any other error. The navigation's badge, the attention page, the dashboard, the tray
and live mode's notification read it, and notifications take their titles from the same entries (`attentionTitle`).

Code: `lib/features/notifications/`, `lib/features/attention/`, `lib/platform/mobile/`, `lib/platform/notifications/`,
`android/app/src/main/kotlin/dev/grzyb/peercat/`.
