# Download clients

A client turns one program's API into Peercat's shared model, so features never know which program they drive.
`lib/domain` holds the model and `lib/clients` the clients; neither imports Flutter. A session ([App structure](app.md))
gets its client from `ClientFactory` in `lib/features/sessions`, which also reads the kept secrets.

## The contract

`DownloadClient.connect` returns `ServerInfo` with the version, the route in use and the `Capability` set; screens
offer only what the set lists. `poll` returns a whole `Snapshot`, also from a client that fetches only changes and
merges them into what it holds; a `hidden` poll fetches only what the tray and notifications need. `details` lets a
client refresh only the part on screen. `execute` takes every `ClientCommand`, `add` every `AddRequest`, and what the
program cannot do throws `Unsupported`. Optional abilities (`ChangeSource`, `CaptchaSource`, `SettingsSource`, ...)
are interfaces of their own. Failures are `ClientFailure` subclasses ([Connections](connections.md)). A client maps
each item's state to `ItemState` and keeps the program's own words in `rawState`.

`ServerHttp` (`lib/clients/http`) is one server's dio connection. It sends credentials with every request, as
Transmission locks out clients that keep retrying after a 401; it accepts a self-signed certificate whose SHA-256
fingerprint the profile pins, repeats a read (never a change) whose connection broke under it, and turns errors into
`ClientFailure`s. Idle connections outlast the tray's polls: 40 s for Transmission, whose daemon closes them at 50 s,
and 70 s for JDownloader.

## Transmission

`TransmissionClient` speaks to Transmission 3.00 and newer in both RPC dialects: the legacy one (`arguments`, `tag`,
names with dashes or in camelCase) before 4.1, JSON-RPC 2.0 with snake_case names from 4.1. Callers of
`TransmissionRpc` use snake_case only; `rpc_names.dart` translates for the legacy dialect, and JSON-RPC batches the
calls of a poll. The version also gates labels on add and `tracker_list` (4.0) and the port test per IP protocol
(4.1); 3.00 answers unknown fields with 0, so fields are asked only of versions that have them.

The first `session_get` goes out as JSON-RPC. The daemon answers 409 with the `X-Transmission-Session-Id` every request
must carry, and an `X-Transmission-Rpc-Version` of 6 or newer means JSON-RPC; behind a proxy that keeps its own session
id no 409 comes and the answer's shape decides. A later 409 hands out a new id and the request goes again; a new id
between polls may mean a restart, so the next poll reads the whole list.

Torrents are keyed by info hash, also their `ItemId`, as the daemon renumbers them on restart. A poll reads the whole
list (first poll, new session id, on screen after a gap of over 45 s or every 15 minutes), every torrent's changing
fields (every 60 s on screen or 5 minutes hidden, which also shows what went away) or else the `recently_active`
torrents of the last 60 s with the removed ids. Rarely changing fields are read again when `edit_date` moves.
Statuses map directly, the waits to `queued`; a stopped torrent past its seeding limit is `finished`, and a tracker
or local error is `error`.

A torrent method without `ids` acts on every torrent, so commands always name theirs: `ItemsCommand` asserts a
non-empty list, `_act` asserts it again, and starting or stopping everything first reads every hash and names them.

## JDownloader

`JDownloaderClient` lists the download list's packages, then the link grabber's (ids start with `grabber/`). Its calls
go through one of three `JdTransport`s:

- My.JDownloader: through the relay, signed and encrypted as below. Connecting first looks for the device in the
  account: JDownloader gets a new id when its Docker container is recreated or its system upgraded, so a device whose id
  is gone is found by its name, unless the account or Peercat's other servers have another device of that name.
- Direct: Peercat asks the device through the relay for its addresses, at most every 5 minutes, and calls the first
  that answers a ping, plain HTTP before HTTPS, in the same encrypted protocol. A call that could not connect, a read
  whose connection broke and a refused session fall back to the relay; a change that may have arrived is not repeated.
- Local API (`JdLocalTransport`): no authentication or encryption of its own, so it belongs in the local network or
  behind an authenticating HTTPS proxy. It takes parameters as JSON values, My.JDownloader each as a JSON string.

Sign-in is the only use of the account's password: SHA-256 of the lower-cased e-mail address, the password and
`server` or `device` gives the login and device secrets. `/my/connect` sends the e-mail address and the app key
`Peercat/<version> (<OS>)`, signed with HMAC-SHA256 of path and query under the login secret, and gets session and
regain tokens back, AES-128-CBC encrypted with it (first half IV, second half key). SHA-256 of a secret and the session
token gives the server token for later `/my/` calls and the device token, which encrypts calls to
`/t_<session>_<device><method>` end to end. Each request carries a growing `rid` that the answer echoes. On
`TOKEN_INVALID` or 407 the session renews with the regain token, else signs in with the kept login secret, and
`onSecretsChanged` stores the new secrets.

Each poll reads `/polling/poll` (totals, state, captchas, running links), the structure change counter and the open
dialogs. Packages and the links of changed ones are read again when the structure or the running set changes, else
every 15 s on screen or 5 minutes hidden, 500 links per page to keep relay answers small. Where the transport reaches
the device and Peercat is on screen, `changes()` long-polls JDownloader's events and the session polls at each batch;
through the relay, polling alone keeps the data fresh. A package has no start of its own: starting enables and
resumes its links, stopping disables them.

A link reports several statuses at once (enabled, final state, plugin progress, skip reason), so `_linkState` maps
them by precedence, and enabled links in the link grabber are `collected`. A package sums up its enabled links:
extracting first, an error only while none is active, all finished `finished`, else the most active link decides.

## Torrent files, sample data and new clients

`TorrentMetainfo.parse` (`lib/clients/torrent_file`) reads a BitTorrent v1 or hybrid `.torrent` for the review before
adding: name, files with the indexes the server selects them by, tracker tiers, the private flag and the info hash,
a SHA-1 over the info dictionary's original bytes. `DemoClient` (`lib/clients/demo`) plays one of three invented
servers inside the app, with transfers that move with the clock and obey commands; it reports the real clients'
capabilities and handles every command, so a new command needs a demo version too.

A new client needs a `ClientKind` and a `ServerConnection` in `lib/domain/server.dart`, their storage in
`lib/data/profile_codec.dart`, a `DownloadClient` on `ServerHttp` in `lib/clients/<program>`, a case in
`ClientFactory` and a step in the server wizard. `ServerConnection`, `ClientCommand` and `AddRequest` are sealed, so
the compiler names every switch the new connection must join and every command the client must answer. Tests use
recorded answers ([CONTRIBUTING](../../CONTRIBUTING.md)).

Code: lib/clients, lib/domain, lib/features/sessions
