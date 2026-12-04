# Connections

Peercat itself sends no telemetry, analytics or crash reports, and its fonts and icons ship inside the app. It
connects only to these places; every HTTP request of its own carries the user agent `Peercat/<version> (<OS>)`.

| Connection | When | Goes to |
|---|---|---|
| Polls and commands | while a session runs, also in the tray and in the background | the profile's addresses |
| My.JDownloader | for servers added through an account | `api.jdownloader.org`, over HTTPS |
| Direct connection | for those servers, when the device offers one | the addresses the device reports |
| Connection test | in the server wizard | the first address: name lookup, TCP, TLS, sign-in |
| Local network search | while its page is open | ports 9091 and 3128 of the hosts in the private networks |
| Updates | the Windows installation and the AppImage | the repository's GitHub releases, or `PEERCAT_UPDATE_SOURCE` |
| Ads | Google Play build only | Google's consent and ad services |

How the clients talk to each program is in [Download clients](clients.md), how often sessions poll in
[App structure](app.md#state), updates in [Desktop](desktop.md) and ads in [Builds](variants.md).
`PEERCAT_UPDATE_SOURCE` names a local folder of releases that replaces GitHub, for trying a release before it is
published ([Releasing](../releasing.md)).

## The user's servers

A Transmission profile keeps several addresses, for example in the LAN, over a VPN and on the internet. `connect` tries
them in order and the first that answers carries every request until the next connect; only an address that cannot be
reached or does not answer in time passes the turn on. The reconnect banner shows how each address fares, and the
screens mark whether one leads to the LAN, a VPN (Tailscale's ranges and `*.ts.net`) or the internet. A lost server
is tried again after 2, 4, 8 and up to 60 seconds, or after its `Retry-After`; refused credentials and an untrusted
certificate wait for the user.

Once a server has shown its items, commands given while it is away wait in the session instead of failing; the
reconnect banner lists them and drops any on request. The first poll that succeeds sends them in order, each once, and
drops one the server now refuses, as for an item removed meanwhile. If the server goes away again, a command whose
connection broke under it may have been carried out and is not sent again; the rest wait on. Refused credentials or an
untrusted certificate clear the queue, which lives only in memory. Adding links or files needs a connected server.

## HTTPS with a self-signed certificate

An `https://` address whose certificate the system does not trust fails with `UntrustedCertificate`. The connection
test then shows the certificate's name, expiry and SHA-256 fingerprint and offers to trust it; the profile keeps the
fingerprint of its DER bytes, and `ServerHttp` accepts exactly that certificate from then on. Any other one, after a
renewal or from a machine in between, fails again. A direct connection to a JDownloader accepts the certificate the
device generates without a pin, as every payload is encrypted with the device key, and tries plain HTTP first.

## Local network search

`LanSearch` asks the hosts of the device's private IPv4 networks, in a larger network only the /24 around the device,
96 at a time with 600 ms each and one plain HTTP request per port. It skips the adapters of virtual machines,
containers, VPNs and mobile data: they lead to networks without the user's servers, each costs seconds, and a carrier
would see the search as a port scan. Transmission shows itself on port 9091 by a 409 with a session id, a 401 whose
realm names Transmission (it needs a password) or a 403 naming `rpc-whitelist` (its allow list leaves this device out);
JDownloader's local API by a JSON answer to `/jd/version` on port 3128.

## Moving servers to a phone

The servers page shows the servers as a QR code with a one-time code beside it; Peercat on Android scans it, asks for
the code and adds the servers with their kept passwords and My.JDownloader secrets. Nothing goes over the network. The
samples, path mappings and addresses of the computer itself (`localhost`, `127.0.0.1`, `::1`), which on the phone
would lead to the phone, stay behind.

The text is `PEERCAT1:` and Base32 (RFC 4648, no padding), which keeps the QR code in its denser alphanumeric mode, of
a version byte (1), the PBKDF2 iterations as four big-endian bytes (100,000), a 16-byte random salt, a 12-byte random
nonce and the zlib-packed JSON list of servers sealed with AES-256-GCM and a 16-byte tag. The key is
PBKDF2-HMAC-SHA256 of the code: eight characters from 32 letters and digits without `0`, `1`, `I` and `O`, about 40
bits, shown as `K7QP-M2XW`; case, spaces and the dash do not count. A reader refuses another version or over
1,000,000 iterations, which would keep a core busy, and a wrong code fails the GCM check.

## What leaves the device

Profiles (names, addresses, user names, pinned fingerprints, the My.JDownloader e-mail address and device) stay in the
app's preferences ([App structure](app.md)). `SecretStore` keeps passwords and My.JDownloader secrets in the system's
secure storage: the Keystore on Android, files encrypted for the user on Windows, the Secret Service on Linux. Without
one, as on a Linux desktop without a Secret Service, they stay in memory until Peercat quits. A profile set to ask
for its password keeps none.

- A Transmission password, or that of a proxy in front of JDownloader's local API, goes to that server with every
  request as HTTP Basic authentication, readable on the way over an `http://` address.
- The My.JDownloader password never leaves the device. Sign-in sends the e-mail address and a signature; Peercat keeps
  secrets derived from the password, which can sign in again, and the session's tokens. The relay sees the device and
  the method of each call, not its parameters or answer.
- Passwords of file-host accounts entered in JDownloader's settings go to that JDownloader.

Code: lib/clients/http, lib/clients/lan_search.dart, lib/data, lib/features/sessions, lib/platform/desktop
