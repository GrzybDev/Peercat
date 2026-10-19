part of 'item.dart';

/// What a torrent is doing, in Transmission's terms.
enum TorrentStatus {
  /// Stopped.
  stopped,

  /// Waiting in the queue to check its data.
  queuedToVerify,

  /// Checking its data.
  verifying,

  /// Waiting in the queue to download.
  queuedToDownload,

  /// Downloading.
  downloading,

  /// Waiting in the queue to seed.
  queuedToSeed,

  /// Seeding.
  seeding,
}

/// The kind of problem a torrent reports.
enum TorrentProblem {
  /// None.
  none,

  /// A tracker sent a warning; the torrent keeps working.
  trackerWarning,

  /// A tracker sent an error.
  trackerError,

  /// A problem on the server, for example missing data.
  localError,
}

/// How strongly a torrent or a file competes for bandwidth.
enum TorrentPriority {
  /// Behind the others.
  low,

  /// Like the others.
  normal,

  /// Ahead of the others.
  high,
}

/// Facts that only torrents have.
final class const TorrentExtras({
  /// The info hash in lowercase hexadecimal.
  required final String infoHash,

  /// The torrent's number on the server, which changes when the server
  /// restarts.
  required final int serverNumber,

  /// What the torrent is doing, in Transmission's terms.
  required final TorrentStatus status,

  /// The kind of problem the torrent reports.
  final TorrentProblem problem = .none,

  /// The size of all files, including those not downloaded, or null until a
  /// magnet link has its metadata.
  final int? totalBytes,

  /// How much of a magnet link's metadata has arrived, from 0 to 1.
  final double metadataProgress = 1,

  /// The bytes downloaded ever, without corrupt data.
  final int downloadedEverBytes = 0,

  /// The bytes uploaded ever.
  final int uploadedEverBytes = 0,

  /// The share ratio, [double.infinity] when nothing was downloaded, or null
  /// when unknown.
  final double? ratio,

  /// The number of connected peers.
  final int peersConnected = 0,

  /// The number of peers this torrent downloads from.
  final int peersSendingToUs = 0,

  /// The number of peers this torrent uploads to.
  final int peersGettingFromUs = 0,

  /// The number of web seeds this torrent downloads from.
  final int webSeedsSendingToUs = 0,

  /// The position in its queue, from 0.
  final int queuePosition = 0,

  /// How strongly the torrent competes for bandwidth.
  final TorrentPriority priority = .normal,

  /// Whether the torrent is private, which keeps it off DHT and peer
  /// exchange.
  final bool isPrivate = false,

  /// Whether the torrent runs but has been idle for longer than the server
  /// allows in its queue.
  final bool isStalled = false,

  /// The host of the torrent's first tracker, or null without trackers.
  final String? trackerHost,

  /// How long the torrent has been seeding in total.
  final Duration seedingTime = .zero,

  /// When data was last sent or received.
  final DateTime? lastActiveAt,
}) extends ItemExtras {
  /// Creates the facts.
  this;
}

/// Everything about one torrent shown in its details.
final class TorrentDetails extends ItemDetails {
  /// Creates the details.
  const new();
}
