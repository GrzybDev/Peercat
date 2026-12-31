import 'package:collection/collection.dart' show ListEquality;
import 'package:meta/meta.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/item.dart';

/// The kinds of download programs Peercat talks to.
enum ClientKind {
  /// Transmission, a torrent client.
  transmission,

  /// JDownloader 2, a downloader for websites and file hosts.
  jdownloader,
}

/// The identity colours of servers, chosen far from the colours of states.
enum ServerColor {
  /// Teal.
  teal,

  /// Violet.
  violet,

  /// Raspberry.
  raspberry,

  /// Slate.
  slate,

  /// Cocoa.
  cocoa,
}

/// A folder on a server and where the same files are on this computer.
@immutable
final class const PathMapping({
  /// The folder as the server sees it.
  required final String remote,

  /// The same folder on this computer.
  required final String local,
}) {
  /// Creates the mapping.
  this;

  @override
  bool operator ==(Object other) =>
      other is PathMapping && other.remote == remote && other.local == local;

  @override
  int get hashCode => Object.hash(remote, local);
}

/// A server the user added: a download program and how to reach it.
///
/// Passwords and tokens are kept in the system's secure storage under the
/// profile's id, never here.
@immutable
final class const ServerProfile({
  /// The profile's id, stable for its lifetime.
  required final String id,

  /// The name the user gave the server.
  required final String name,

  /// How to reach the server.
  required final ServerConnection connection,

  /// The server's identity colour, shown with its monogram.
  final ServerColor color = .teal,

  /// Whether the password is asked for at each connection instead of being
  /// kept.
  final bool askForPassword = false,

  /// Where the server's folders are on this computer.
  final List<PathMapping> pathMappings = const [],
}) {
  /// Creates a profile.
  this;

  /// The letter that stands for the server next to its items.
  String get monogram {
    final name = this.name.trim();
    return name.isEmpty
        ? '?'
        : String.fromCharCode(name.runes.first).toUpperCase();
  }

  /// Returns the profile with the given fields replaced.
  ///
  /// [name] the new name.
  /// [connection] the new connection settings.
  /// [color] the new identity colour.
  /// [askForPassword] whether to ask for the password at each connection.
  /// [pathMappings] the new folder mappings.
  ServerProfile copyWith({
    String? name,
    ServerConnection? connection,
    ServerColor? color,
    bool? askForPassword,
    List<PathMapping>? pathMappings,
  }) => ServerProfile(
    id: id,
    name: name ?? this.name,
    connection: connection ?? this.connection,
    color: color ?? this.color,
    askForPassword: askForPassword ?? this.askForPassword,
    pathMappings: pathMappings ?? this.pathMappings,
  );

  @override
  bool operator ==(Object other) =>
      other is ServerProfile &&
      other.id == id &&
      other.name == name &&
      other.connection == connection &&
      other.color == color &&
      other.askForPassword == askForPassword &&
      const ListEquality<PathMapping>().equals(
        other.pathMappings,
        pathMappings,
      );

  @override
  int get hashCode => Object.hash(id, name, connection, color, askForPassword);
}

/// How to reach a server.
sealed class ServerConnection {
  /// Creates the connection settings.
  const new();

  /// The kind of program behind the connection.
  ClientKind get kind;
}

/// A Transmission daemon reached over its RPC interface.
@immutable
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

  @override
  bool operator ==(Object other) =>
      other is TransmissionConnection &&
      const ListEquality<Uri>().equals(other.addresses, addresses) &&
      other.username == username &&
      other.pinnedCertificate == pinnedCertificate;

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(addresses), username, pinnedCertificate);
}

/// A JDownloader reached through My.JDownloader, directly in the network when
/// possible.
@immutable
final class const MyJDownloaderConnection({
  /// The e-mail address of the My.JDownloader account.
  required final String email,

  /// The id of the JDownloader device in that account.
  required final String deviceId,

  /// The device's name in the account, which finds the device again when its
  /// id changes.
  required final String deviceName,

  /// Whether to connect to the device directly when it is reachable.
  final bool preferDirect = true,
}) implements ServerConnection {
  /// Creates the settings.
  this;

  @override
  ClientKind get kind => .jdownloader;

  @override
  bool operator ==(Object other) =>
      other is MyJDownloaderConnection &&
      other.email == email &&
      other.deviceId == deviceId &&
      other.deviceName == deviceName &&
      other.preferDirect == preferDirect;

  @override
  int get hashCode => Object.hash(email, deviceId, deviceName, preferDirect);
}

/// A JDownloader reached through its local API, which has no authentication
/// of its own.
@immutable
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

  @override
  bool operator ==(Object other) =>
      other is JDownloaderLocalConnection &&
      other.address == address &&
      other.username == username &&
      other.pinnedCertificate == pinnedCertificate;

  @override
  int get hashCode => Object.hash(address, username, pinnedCertificate);
}

/// The invented servers of the sample data.
enum DemoServer {
  /// A Transmission on a home NAS.
  nas,

  /// A Transmission on a rented seedbox.
  seedbox,

  /// A JDownloader on a computer.
  computer,
}

/// Sample data that runs inside Peercat, for trying it without a server.
@immutable
final class const DemoConnection({
  /// The invented server.
  required final DemoServer server,
}) implements ServerConnection {
  /// Creates the settings.
  this;

  @override
  ClientKind get kind => server == .computer ? .jdownloader : .transmission;

  @override
  bool operator ==(Object other) =>
      other is DemoConnection && other.server == server;

  @override
  int get hashCode => server.hashCode;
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

  /// The download limit in force in bytes per second, or null for none.
  final int? downloadLimit,

  /// The upload limit in force in bytes per second, or null for none.
  final int? uploadLimit,

  /// The download limit outside the slow mode, or null for none.
  final int? normalDownloadLimit,

  /// The upload limit outside the slow mode, or null for none.
  final int? normalUploadLimit,

  /// Whether the alternative, slower limits apply, or null when the server
  /// has none.
  final bool? alternativeSpeed,

  /// The free space in the default download folder, or null when unknown.
  final int? freeBytes,

  /// What all downloads do, or null for servers that start and stop only
  /// single items.
  final DownloadsState? downloadsState,

  /// What the server moved since it last started, or null when it does not
  /// tell.
  final TransferTotals? sessionTotals,

  /// What the server moved since it was set up, or null when it does not
  /// tell.
  final TransferTotals? allTimeTotals,
}) {
  /// Creates the numbers.
  this;
}

/// What a server moved over a span of time.
final class const TransferTotals({
  /// The bytes downloaded.
  required final int downloadedBytes,

  /// The bytes uploaded.
  required final int uploadedBytes,

  /// How many torrents were added.
  required final int filesAdded,

  /// How long the server ran.
  required final Duration active,

  /// How many times the server started.
  required final int starts,
}) {
  /// Creates the totals.
  this;

  /// The bytes uploaded per byte downloaded, or null before any download.
  double? get ratio =>
      downloadedBytes == 0 ? null : uploadedBytes / downloadedBytes;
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
