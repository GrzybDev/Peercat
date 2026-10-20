/// Link-container formats that JDownloader imports into its link grabber.
enum ContainerType {
  /// JDownloader's encrypted link container.
  dlc,

  /// CryptLoad container.
  ccf,

  /// RapidShare download file.
  rsdf,

  /// Secure FTP download list.
  sfdl,

  /// Simple file transfer list.
  sft,

  /// Metalink 3 download description.
  metalink,

  /// Metalink 4 download description.
  meta4,

  /// JDownloader folder-watch job.
  crawljob,

  /// Usenet download description.
  nzb,
}

/// A link or file that the operating system handed over to Peercat.
sealed class IntakeItem {
  const new();

  /// Recognises one launch argument, or returns null for anything Peercat
  /// cannot open.
  ///
  /// [argument] a command-line argument: a magnet link or a file path.
  static IntakeItem? parse(String argument) {
    final value = argument.trim();
    if (value.toLowerCase().startsWith('magnet:?')) {
      final uri = Uri.tryParse(value);
      return uri == null ? null : MagnetLink(uri);
    }
    final extension = _extensionOf(value);
    if (extension == 'torrent') return TorrentFile(value);
    final container = ContainerType.values.asNameMap()[extension];
    return container == null ? null : ContainerFile(value, container);
  }

  /// Recognises the launch arguments Peercat can open, skipping the rest.
  ///
  /// [arguments] the command-line arguments of a launch.
  static List<IntakeItem> parseAll(Iterable<String> arguments) => [
    for (final argument in arguments) ?parse(argument),
  ];

  // Both separators count, so Windows paths parse the same on every platform.
  static String _extensionOf(String path) {
    final dot = path.lastIndexOf('.');
    final separator = path.lastIndexOf(RegExp(r'[\\/]'));
    return dot > separator ? path.substring(dot + 1).toLowerCase() : '';
  }
}

/// A `magnet:` link.
final class MagnetLink extends IntakeItem {
  /// Wraps a parsed magnet link.
  ///
  /// [uri] the link.
  const new(this.uri);

  /// The link.
  final Uri uri;
}

/// A `.torrent` file on this computer.
final class TorrentFile extends IntakeItem {
  /// Wraps the path of a torrent file.
  ///
  /// [path] the file's path.
  const new(this.path);

  /// The file's path.
  final String path;
}

/// Text another app shared with Peercat, such as a message with links.
final class SharedText extends IntakeItem {
  /// Wraps shared text.
  ///
  /// [text] the text.
  const new(this.text);

  /// The text.
  final String text;
}

/// A JDownloader link container on this computer.
final class ContainerFile extends IntakeItem {
  /// Wraps the path of a link container.
  ///
  /// [path] the file's path.
  /// [type] the container's format.
  const new(this.path, this.type);

  /// The file's path.
  final String path;

  /// The container's format.
  final ContainerType type;
}
