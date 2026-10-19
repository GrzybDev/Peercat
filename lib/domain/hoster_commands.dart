part of 'command.dart';

/// Where all downloads of a server go next.
enum DownloadsControl {
  /// Start downloading.
  start,

  /// Pause running downloads, keeping their connections.
  pause,

  /// Stop all downloads.
  stop,
}

/// Starts, pauses or stops all downloads of a server at once.
final class ControlDownloads extends ClientCommand {
  /// Creates the command.
  ///
  /// [control] what to do.
  const new(this.control);

  /// What to do.
  final DownloadsControl control;
}
