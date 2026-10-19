part of 'command.dart';

/// Asks the trackers of torrents for more peers now.
final class ReannounceItems extends ItemsCommand {
  /// Creates the command.
  ///
  /// [ids] the torrents.
  new(super.ids);
}

/// Chooses whether files of a torrent are downloaded.
final class SetFilesWanted extends ClientCommand {
  /// Creates the command.
  ///
  /// [id] the torrent.
  /// [files] the indexes of the files, at least one.
  /// [wanted] whether to download them.
  new(this.id, this.files, {required this.wanted})
    : assert(files.isNotEmpty, 'At least one file');

  /// The torrent.
  final ItemId id;

  /// The indexes of the files.
  final List<int> files;

  /// Whether to download the files.
  final bool wanted;
}

/// Sets how strongly files of a torrent compete for bandwidth.
final class SetFilesPriority extends ClientCommand {
  /// Creates the command.
  ///
  /// [id] the torrent.
  /// [files] the indexes of the files, at least one.
  /// [priority] the priority they get.
  new(this.id, this.files, this.priority)
    : assert(files.isNotEmpty, 'At least one file');

  /// The torrent.
  final ItemId id;

  /// The indexes of the files.
  final List<int> files;

  /// The priority the files get.
  final TorrentPriority priority;
}

/// Renames a file or folder inside a torrent.
final class RenameTorrentPath extends ClientCommand {
  /// Creates the command.
  ///
  /// [id] the torrent.
  /// [path] the file or folder as [TorrentFileEntry.path] shows it.
  /// [name] the new last part of the path.
  const new(this.id, this.path, this.name);

  /// The torrent.
  final ItemId id;

  /// The file or folder as [TorrentFileEntry.path] shows it.
  final String path;

  /// The new last part of the path.
  final String name;
}

/// Changes options of torrents; every option left null stays as it is.
final class SetTorrentOptions extends ItemsCommand {
  /// Creates the command.
  ///
  /// [ids] the torrents.
  /// [downloadLimited] whether the download speed is limited.
  /// [downloadLimit] the download limit in bytes per second.
  /// [uploadLimited] whether the upload speed is limited.
  /// [uploadLimit] the upload limit in bytes per second.
  /// [ratioMode] where the share ratio limit comes from.
  /// [ratioLimit] the torrents' own share ratio limit.
  /// [idleMode] where the idle seeding limit comes from.
  /// [idleLimit] the torrents' own idle seeding limit.
  /// [peerLimit] the largest number of connected peers.
  /// [priority] how strongly the torrents compete for bandwidth.
  /// [honorsSessionLimits] whether the server's overall limits apply too.
  /// [queuePosition] the position in the queue, from 0.
  /// [group] the bandwidth group, empty for none.
  /// [sequentialDownload] whether pieces are downloaded in order.
  new(
    super.ids, {
    this.downloadLimited,
    this.downloadLimit,
    this.uploadLimited,
    this.uploadLimit,
    this.ratioMode,
    this.ratioLimit,
    this.idleMode,
    this.idleLimit,
    this.peerLimit,
    this.priority,
    this.honorsSessionLimits,
    this.queuePosition,
    this.group,
    this.sequentialDownload,
  });

  /// Whether the download speed is limited.
  final bool? downloadLimited;

  /// The download limit in bytes per second.
  final int? downloadLimit;

  /// Whether the upload speed is limited.
  final bool? uploadLimited;

  /// The upload limit in bytes per second.
  final int? uploadLimit;

  /// Where the share ratio limit comes from.
  final SeedLimitMode? ratioMode;

  /// The torrents' own share ratio limit.
  final double? ratioLimit;

  /// Where the idle seeding limit comes from.
  final SeedLimitMode? idleMode;

  /// The torrents' own idle seeding limit.
  final Duration? idleLimit;

  /// The largest number of connected peers.
  final int? peerLimit;

  /// How strongly the torrents compete for bandwidth.
  final TorrentPriority? priority;

  /// Whether the server's overall limits apply too.
  final bool? honorsSessionLimits;

  /// The position in the queue, from 0.
  final int? queuePosition;

  /// The bandwidth group, empty for none.
  final String? group;

  /// Whether pieces are downloaded in order.
  final bool? sequentialDownload;
}

/// Adds trackers to a torrent, each in a tier of its own after the others.
final class AddTrackers extends ClientCommand {
  /// Creates the command.
  ///
  /// [id] the torrent.
  /// [announceUrls] the announce URLs, at least one.
  new(this.id, this.announceUrls)
    : assert(announceUrls.isNotEmpty, 'At least one tracker');

  /// The torrent.
  final ItemId id;

  /// The announce URLs.
  final List<String> announceUrls;
}

/// Removes trackers from a torrent.
final class RemoveTrackers extends ClientCommand {
  /// Creates the command.
  ///
  /// [id] the torrent.
  /// [trackerIds] the ids of the trackers, at least one.
  new(this.id, this.trackerIds)
    : assert(trackerIds.isNotEmpty, 'At least one tracker');

  /// The torrent.
  final ItemId id;

  /// The ids of the trackers, as [TorrentTracker.id] shows them.
  final List<int> trackerIds;
}

/// Changes the announce URL of a tracker of a torrent.
final class ReplaceTracker extends ClientCommand {
  /// Creates the command.
  ///
  /// [id] the torrent.
  /// [trackerId] the tracker's id.
  /// [announceUrl] the new announce URL.
  const new(this.id, this.trackerId, this.announceUrl);

  /// The torrent.
  final ItemId id;

  /// The tracker's id, as [TorrentTracker.id] shows it.
  final int trackerId;

  /// The new announce URL.
  final String announceUrl;
}
