part of 'command.dart';

/// Asks the trackers of torrents for more peers now.
final class ReannounceItems extends ItemsCommand {
  /// Creates the command.
  ///
  /// [ids] the torrents.
  new(super.ids);
}
