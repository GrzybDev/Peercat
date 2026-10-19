import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/item.dart';

/// The kinds of download programs Peercat talks to.
enum ClientKind {
  /// Transmission, a torrent client.
  transmission,

  /// JDownloader 2, a downloader for websites and file hosts.
  jdownloader,
}

/// A server the user added: a download program and how to reach it.
///
/// Passwords and tokens are kept in the system's secure storage under the
/// profile's id, never here.
final class const ServerProfile({
  /// The profile's id, stable for its lifetime.
  required final String id,

  /// The name the user gave the server.
  required final String name,

  /// How to reach the server.
  required final ServerConnection connection,
}) {
  /// Creates a profile.
  this;
}

/// How to reach a server.
sealed class ServerConnection {
  /// Creates the connection settings.
  const new();

  /// The kind of program behind the connection.
  ClientKind get kind;
}

/// A Transmission daemon reached over its RPC interface.
final class const TransmissionConnection({
  /// The addresses to try in order, for example the LAN, a VPN and the
  /// internet, each including the RPC path.
  required final List<Uri> addresses,

  /// The user name for HTTP authentication, if the daemon requires one.
  final String? username,

  /// The SHA-256 fingerprint of a trusted self-signed certificate, if any.
  final String? pinnedCertificate,
}) implements ServerConnection {
  /// Creates the settings.
  this;

  @override
  ClientKind get kind => .transmission;
}

/// A JDownloader reached through My.JDownloader, directly in the network when
/// possible.
final class const MyJDownloaderConnection({
  /// The e-mail address of the My.JDownloader account.
  required final String email,

  /// The id of the JDownloader device in that account.
  required final String deviceId,

  /// The device's name, as shown in the account.
  required final String deviceName,

  /// Whether to connect to the device directly when it is reachable.
  final bool preferDirect = true,
}) implements ServerConnection {
  /// Creates the settings.
  this;

  @override
  ClientKind get kind => .jdownloader;
}

/// A JDownloader reached through its local API, which has no authentication
/// of its own.
final class const JDownloaderLocalConnection({
  /// The address of the local API.
  required final Uri address,

  /// The user name for an authenticating proxy in front of it, if any.
  final String? username,

  /// The SHA-256 fingerprint of a trusted self-signed certificate, if any.
  final String? pinnedCertificate,
}) implements ServerConnection {
  /// Creates the settings.
  this;

  @override
  ClientKind get kind => .jdownloader;
}

/// What a connected server is and can do.
final class const ServerInfo({
  /// The kind of program.
  required final ClientKind kind,

  /// The program's version as it reports it.
  required final String version,

  /// What the server supports.
  required final Set<Capability> capabilities,

  /// How the server is reached, for example the address in use or "relay".
  final String? route,
}) {
  /// Creates the info.
  this;
}

/// What all downloads of a server do, for servers that run them as a whole.
enum DownloadsState {
  /// Downloading.
  running,

  /// Paused, keeping the connections at a crawl.
  paused,

  /// Not downloading.
  stopped,
}

/// The server-wide numbers shown next to its items.
final class const ServerStats({
  /// The download speed in bytes per second.
  final int downloadRate = 0,

  /// The upload speed in bytes per second.
  final int uploadRate = 0,

  /// The download limit in bytes per second, or null for none.
  final int? downloadLimit,

  /// The upload limit in bytes per second, or null for none.
  final int? uploadLimit,

  /// Whether the alternative, slower limits apply, or null when the server
  /// has none.
  final bool? alternativeSpeed,

  /// The free space in the default download folder, or null when unknown.
  final int? freeBytes,

  /// What all downloads do, or null for servers that start and stop only
  /// single items.
  final DownloadsState? downloadsState,
}) {
  /// Creates the numbers.
  this;
}

/// The state of a server at one moment.
final class const Snapshot({
  /// Every item on the server.
  required final List<DownloadItem> items,

  /// The server-wide numbers.
  required final ServerStats stats,

  /// What needs a person on this server.
  final List<AttentionItem> attention = const [],
}) {
  /// Creates the snapshot.
  this;
}
