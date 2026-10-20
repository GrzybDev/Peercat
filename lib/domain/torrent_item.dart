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

/// Where a torrent's seeding limit comes from.
enum SeedLimitMode {
  /// The server's global setting.
  global,

  /// The torrent's own limit.
  custom,

  /// No limit.
  unlimited,
}

/// What a tracker of a torrent is doing now.
enum TrackerActivity {
  /// Nothing, for example because the torrent is stopped.
  inactive,

  /// Waiting for the next announce.
  waiting,

  /// Waiting for its turn to announce.
  queued,

  /// Announcing now.
  active,
}

/// Facts that only torrents have.
@immutable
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

  @override
  bool operator ==(Object other) =>
      other is TorrentExtras &&
      other.infoHash == infoHash &&
      other.serverNumber == serverNumber &&
      other.status == status &&
      other.problem == problem &&
      other.totalBytes == totalBytes &&
      other.metadataProgress == metadataProgress &&
      other.downloadedEverBytes == downloadedEverBytes &&
      other.uploadedEverBytes == uploadedEverBytes &&
      other.ratio == ratio &&
      other.peersConnected == peersConnected &&
      other.peersSendingToUs == peersSendingToUs &&
      other.peersGettingFromUs == peersGettingFromUs &&
      other.webSeedsSendingToUs == webSeedsSendingToUs &&
      other.queuePosition == queuePosition &&
      other.priority == priority &&
      other.isPrivate == isPrivate &&
      other.isStalled == isStalled &&
      other.trackerHost == trackerHost &&
      other.seedingTime == seedingTime &&
      other.lastActiveAt == lastActiveAt;

  @override
  int get hashCode => Object.hash(infoHash, status, problem, uploadedEverBytes);
}

/// Everything about one torrent shown in its details.
final class const TorrentDetails({
  /// The torrent as the list shows it, fetched together with the details.
  required final DownloadItem item,

  /// The files in torrent order.
  required final List<TorrentFileEntry> files,

  /// The trackers, ordered by tier.
  required final List<TorrentTracker> trackers,

  /// The connected peers.
  required final List<TorrentPeer> peers,

  /// The options that can be changed.
  required final TorrentOptions options,

  /// The corrupt bytes downloaded and thrown away.
  final int corruptBytes = 0,

  /// The bytes downloaded and checked.
  final int verifiedBytes = 0,

  /// The bytes downloaded and not checked yet.
  final int uncheckedBytes = 0,

  /// The wanted bytes still missing that the connected peers have.
  final int availableBytes = 0,

  /// The number of pieces.
  final int pieceCount = 0,

  /// The size of a piece in bytes.
  final int pieceSize = 0,

  /// How long the torrent has been downloading in total.
  final Duration downloadingTime = .zero,

  /// When the torrent was last started.
  final DateTime? startedAt,

  /// When the torrent file was created.
  final DateTime? createdAt,

  /// The program that created the torrent file.
  final String? creator,

  /// The comment in the torrent file.
  final String? comment,

  /// The magnet link of the torrent.
  final String? magnetLink,
}) extends ItemDetails {
  /// Creates the details.
  this;

  /// The seeders in the swarm as the best-informed tracker counts them, or
  /// null when no tracker knows.
  int? get swarmSeeders => _swarmCount((tracker) => tracker.seeders);

  /// The leechers in the swarm as the best-informed tracker counts them, or
  /// null when no tracker knows.
  int? get swarmLeechers => _swarmCount((tracker) => tracker.leechers);

  // Backup trackers of a tier are not asked, so their counts are stale.
  int? _swarmCount(int? Function(TorrentTracker tracker) count) => trackers
      .where((tracker) => !tracker.isBackup)
      .map(count)
      .nonNulls
      .fold<int?>(
        null,
        (best, value) => best == null || value > best ? value : best,
      );
}

/// One file of a torrent.
final class const TorrentFileEntry({
  /// The file's position in the torrent, used to select it.
  required final int index,

  /// The path inside the download folder, with `/` between the parts; for a
  /// torrent of several files it starts with the torrent's folder.
  required final String path,

  /// The size in bytes.
  required final int sizeBytes,

  /// The bytes already downloaded.
  required final int doneBytes,

  /// Whether the file is downloaded.
  required final bool wanted,

  /// How strongly the file competes for bandwidth within its torrent.
  required final TorrentPriority priority,
}) {
  /// Creates the file.
  this;
}

/// One tracker of a torrent with what it last reported.
final class const TorrentTracker({
  /// The tracker's id within the torrent, used to edit it.
  required final int id,

  /// The tier, from 0; trackers of one tier stand in for each other.
  required final int tier,

  /// The announce URL.
  required final String announce,

  /// The host of the announce URL.
  required final String host,

  /// What the tracker is doing now.
  final TrackerActivity activity = .inactive,

  /// Whether the tracker only stands in for another one of its tier.
  final bool isBackup = false,

  /// Whether the last announce succeeded, or null before the first one.
  final bool? lastAnnounceSucceeded,

  /// The tracker's answer to the last announce, or null before the first one.
  final String? lastAnnounceResult,

  /// When the torrent last announced to the tracker.
  final DateTime? lastAnnounceAt,

  /// When the torrent announces next, while it waits for that.
  final DateTime? nextAnnounceAt,

  /// The seeders the tracker knows, or null when it does not say.
  final int? seeders,

  /// The leechers the tracker knows, or null when it does not say.
  final int? leechers,

  /// How often the tracker saw the torrent completed, or null when it does
  /// not say.
  final int? downloads,
}) {
  /// Creates the tracker.
  this;
}

/// One peer connected to a torrent.
final class const TorrentPeer({
  /// The IP address.
  required final String address,

  /// The port.
  required final int port,

  /// The peer's program, as the server recognises it.
  final String client = '',

  /// The server's letters describing the connection, for example `E` for
  /// encrypted.
  final String flags = '',

  /// How much of the torrent the peer has, from 0 to 1.
  final double progress = 0,

  /// The download speed from the peer in bytes per second.
  final int downloadRate = 0,

  /// The upload speed to the peer in bytes per second.
  final int uploadRate = 0,

  /// Whether the connection is encrypted.
  final bool isEncrypted = false,

  /// Whether the connection uses uTP instead of TCP.
  final bool isUtp = false,

  /// Whether the peer connected to the server.
  final bool isIncoming = false,

  /// The peer's country as an ISO 3166 code, or null when unknown.
  final String? countryCode,
}) {
  /// Creates the peer.
  this;
}

/// The options of one torrent that can be changed.
final class const TorrentOptions({
  /// Whether the download speed is limited.
  required final bool downloadLimited,

  /// The download limit in bytes per second, kept while it is off.
  required final int downloadLimit,

  /// Whether the upload speed is limited.
  required final bool uploadLimited,

  /// The upload limit in bytes per second, kept while it is off.
  required final int uploadLimit,

  /// Where the share ratio limit comes from.
  required final SeedLimitMode ratioMode,

  /// The torrent's own share ratio limit.
  required final double ratioLimit,

  /// Where the idle seeding limit comes from.
  required final SeedLimitMode idleMode,

  /// The torrent's own idle seeding limit.
  required final Duration idleLimit,

  /// The largest number of connected peers.
  required final int peerLimit,

  /// How strongly the torrent competes for bandwidth.
  required final TorrentPriority priority,

  /// Whether the server's overall limits apply to the torrent too.
  required final bool honorsSessionLimits,

  /// The position in its queue, from 0.
  required final int queuePosition,

  /// The bandwidth group, empty for none, or null when the server has no
  /// groups.
  final String? group,

  /// Whether pieces are downloaded in order, or null when the server cannot.
  final bool? sequentialDownload,
}) {
  /// Creates the options.
  this;
}
