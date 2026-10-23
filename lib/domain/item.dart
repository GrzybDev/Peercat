import 'package:collection/collection.dart' show ListEquality;
import 'package:meta/meta.dart';

part 'hoster_item.dart';
part 'torrent_item.dart';

/// Identifies an item across servers.
@immutable
final class const ItemId(
  /// The id of the server profile the item belongs to.
  final String serverId,

  /// The item's id on its server.
  final String nativeId,
) {
  /// Creates an item id.
  this;

  @override
  bool operator ==(Object other) =>
      other is ItemId &&
      other.serverId == serverId &&
      other.nativeId == nativeId;

  @override
  int get hashCode => Object.hash(serverId, nativeId);

  @override
  String toString() => '$serverId/$nativeId';
}

/// What an item is doing, in the same terms for every client.
enum ItemState {
  /// Receiving data.
  downloading,

  /// Complete and sending data to others.
  seeding,

  /// Stopped by the user.
  stopped,

  /// Waiting in the client's queue.
  queued,

  /// Collected for review and not in the download queue yet; nothing
  /// downloads until it is started.
  collected,

  /// Checking the data already on disk.
  verifying,

  /// Waiting for a file host, for example a wait time before a free download.
  waitingForHost,

  /// Waiting for a person, for example to solve a captcha.
  waitingForUser,

  /// Unpacking downloaded archives.
  extracting,

  /// Done, with nothing left to do: downloaded or, for a torrent, seeded up
  /// to its limit.
  finished,

  /// Stopped by an error that needs attention.
  error,
}

/// One transfer on a server: a torrent or a package of links.
@immutable
final class const DownloadItem({
  /// The item's id.
  required final ItemId id,

  /// The name shown in lists.
  required final String name,

  /// What the item is doing.
  required final ItemState state,

  /// The server's own description of the state, shown in details because the
  /// shared states cannot carry every client's nuance.
  required final String rawState,

  /// The facts that only one kind of client has.
  required final ItemExtras extras,

  /// How much is done, from 0 to 1, or null when unknown.
  final double? progress,

  /// The total size in bytes, or null when unknown.
  final int? sizeBytes,

  /// The bytes already downloaded, or null when unknown.
  final int? doneBytes,

  /// The download speed in bytes per second.
  final int downloadRate = 0,

  /// The upload speed in bytes per second.
  final int uploadRate = 0,

  /// The time left, or null when unknown or not downloading.
  final Duration? eta,

  /// When the item was added.
  final DateTime? addedAt,

  /// When the item finished downloading.
  final DateTime? finishedAt,

  /// The folder the item downloads to, as the server sees it.
  final String? savePath,

  /// The error message, when the state is [ItemState.error].
  final String? errorText,

  /// The labels attached to the item.
  final Set<String> labels = const {},
}) {
  /// Creates an item.
  this;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DownloadItem &&
          other.id == id &&
          other.name == name &&
          other.state == state &&
          other.rawState == rawState &&
          other.extras == extras &&
          other.progress == progress &&
          other.sizeBytes == sizeBytes &&
          other.doneBytes == doneBytes &&
          other.downloadRate == downloadRate &&
          other.uploadRate == uploadRate &&
          other.eta == eta &&
          other.addedAt == addedAt &&
          other.finishedAt == finishedAt &&
          other.savePath == savePath &&
          other.errorText == errorText &&
          _sameSet(other.labels, labels);

  @override
  int get hashCode => Object.hash(id, state, progress, downloadRate, eta);

  /// The item with other speeds and time left, as averaging gives them.
  ///
  /// [downloadRate] the download speed.
  /// [uploadRate] the upload speed.
  /// [eta] the time left.
  DownloadItem withSpeeds({
    required int downloadRate,
    required int uploadRate,
    required Duration? eta,
  }) => DownloadItem(
    id: id,
    name: name,
    state: state,
    rawState: rawState,
    extras: extras,
    progress: progress,
    sizeBytes: sizeBytes,
    doneBytes: doneBytes,
    downloadRate: downloadRate,
    uploadRate: uploadRate,
    eta: eta,
    addedAt: addedAt,
    finishedAt: finishedAt,
    savePath: savePath,
    errorText: errorText,
    labels: labels,
  );
}

/// Facts about an item that only one kind of client has.
sealed class ItemExtras {
  /// Creates the facts.
  const new();
}

/// Everything about one item shown in its details.
sealed class ItemDetails {
  /// Creates the details.
  const new();
}

/// Something on a server that needs a person, for example a captcha.
sealed class AttentionItem {
  /// Creates the attention item.
  const new();
}

bool _sameSet<T>(Set<T> a, Set<T> b) =>
    identical(a, b) || (a.length == b.length && a.containsAll(b));
