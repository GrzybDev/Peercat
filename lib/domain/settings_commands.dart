part of 'command.dart';

/// Changes options of a Transmission daemon.
final class SetDaemonOptions extends ClientCommand {
  /// Creates the command.
  ///
  /// [options] the options that change; the others stay.
  const new(this.options);

  /// The options that change.
  final DaemonOptions options;
}

/// Downloads the blocklist again from its address.
final class UpdateBlocklist extends ClientCommand {
  /// Creates the command.
  const new();
}

/// Changes options of a JDownloader.
final class SetJDownloaderOptions extends ClientCommand {
  /// Creates the command.
  ///
  /// [options] the options that change; the others stay.
  const new(this.options);

  /// The options that change.
  final JDownloaderOptions options;
}

/// Reconnects the internet connection now for a new address.
final class ReconnectNow extends ClientCommand {
  /// Creates the command.
  const new();
}
