import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';

/// Where this computer finds a path of a server: through the first of the
/// server's mappings whose folder holds it, or as it is when the server runs
/// on this computer; null when neither applies.
///
/// [server] the server.
/// [path] the path as the server names it.
/// [separator] this computer's path separator.
String? localPathOf(
  ServerProfile server,
  String path, {
  required String separator,
}) {
  for (final mapping in server.pathMappings) {
    if (_below(mapping.remote, path) case final rest?) {
      return _join(mapping.local, rest, separator);
    }
  }
  return runsHere(server) ? path : null;
}

/// The file or folder of an item on this computer, or null when Peercat
/// cannot tell where it is.
///
/// [server] the item's server.
/// [item] the item.
/// [separator] this computer's path separator.
String? localTargetOf(
  ServerProfile server,
  DownloadItem item, {
  required String separator,
}) {
  final folder = item.savePath;
  if (folder == null || folder.isEmpty) return null;
  final local = localPathOf(server, folder, separator: separator);
  if (local == null) return null;
  // A torrent's name is its file or top folder inside the download folder;
  // a package's folder holds its files.
  return switch (item.extras) {
    TorrentExtras() => _join(local, item.name, separator),
    _ => local,
  };
}

/// Whether a server runs on this computer, so its paths are this
/// computer's paths too.
///
/// [server] the server.
bool runsHere(ServerProfile server) => switch (server.connection) {
  TransmissionConnection(:final addresses) =>
    addresses.isNotEmpty && isLoopback(addresses.first.host),
  JDownloaderLocalConnection(:final address) => isLoopback(address.host),
  MyJDownloaderConnection() || DemoConnection() => false,
};

/// Whether a host is the device itself.
///
/// [host] the host of an address.
bool isLoopback(String host) =>
    host == 'localhost' ||
    host == '127.0.0.1' ||
    host == '::1' ||
    host == '[::1]';

// The part of [path] below [folder], without a leading separator, or null
// when [path] is not inside it. Windows paths compare without case, as
// Windows does.
String? _below(String folder, String path) {
  final windows = RegExp(r'^[A-Za-z]:|\\').hasMatch(folder);
  String norm(String value) {
    final slashes = value.replaceAll(r'\', '/');
    return windows ? slashes.toLowerCase() : slashes;
  }

  var prefix = norm(folder);
  while (prefix.endsWith('/')) {
    prefix = prefix.substring(0, prefix.length - 1);
  }
  final full = norm(path);
  if (full == prefix || full == '$prefix/') return '';
  if (!full.startsWith('$prefix/')) return null;
  return path.substring(prefix.length + 1);
}

String _join(String base, String rest, String separator) {
  if (rest.isEmpty) return base;
  final tail = rest.replaceAll(RegExp(r'[\\/]'), separator);
  return base.endsWith('/') || base.endsWith(r'\')
      ? '$base$tail'
      : '$base$separator$tail';
}
