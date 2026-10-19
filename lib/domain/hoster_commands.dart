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

/// A command for chosen links of packages.
sealed class LinksCommand extends ClientCommand {
  /// Creates the command.
  ///
  /// [links] the links, at least one.
  new(this.links) : assert(links.isNotEmpty, 'At least one link');

  /// The links.
  final List<ItemId> links;
}

/// Downloads links again from the start, for example after an error.
final class ResetLinks extends LinksCommand {
  /// Creates the command.
  ///
  /// [links] the links in the download list.
  new(super.links);
}

/// Starts links now, ahead of the queue and of waits.
final class ForceLinks extends LinksCommand {
  /// Creates the command.
  ///
  /// [links] the links in the download list.
  new(super.links);
}

/// Allows or forbids links to download.
final class SetLinksEnabled extends LinksCommand {
  /// Creates the command.
  ///
  /// [links] the links.
  /// [enabled] whether they may download.
  new(super.links, {required this.enabled});

  /// Whether the links may download.
  final bool enabled;
}

/// Changes how urgently links download.
final class SetLinksPriority extends LinksCommand {
  /// Creates the command.
  ///
  /// [links] the links.
  /// [priority] the new priority.
  new(super.links, this.priority);

  /// The new priority.
  final HosterPriority priority;
}

/// Moves reviewed packages from the link grabber to the download list.
final class MoveToDownloadList extends ItemsCommand {
  /// Creates the command.
  ///
  /// [ids] the packages in the link grabber.
  new(super.ids);
}
