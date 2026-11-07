import 'dart:collection';

import 'package:collection/collection.dart';
import 'package:peercat/domain/item.dart';

/// Fields that rarely change, fetched with the full list and again when a
/// torrent's edit date moves.
const staticFields = [
  'id',
  'hash_string',
  'name',
  'total_size',
  'added_date',
  'is_private',
  'download_dir',
  'trackers',
];

/// Fields fetched for the torrents that changed since the last poll.
const dynamicFields = [
  'id',
  'hash_string',
  'status',
  'error',
  'error_string',
  'percent_done',
  'metadata_percent_complete',
  'recheck_progress',
  'rate_download',
  'rate_upload',
  'eta',
  'left_until_done',
  'size_when_done',
  'downloaded_ever',
  'uploaded_ever',
  'upload_ratio',
  'peers_connected',
  'peers_sending_to_us',
  'peers_getting_from_us',
  'webseeds_sending_to_us',
  'queue_position',
  'bandwidth_priority',
  'is_finished',
  'is_stalled',
  'done_date',
  'activity_date',
  'edit_date',
  'seconds_seeding',
  'labels',
];

/// Fields of one torrent's details, besides those of the list.
const detailFields = [
  'corrupt_ever',
  'have_valid',
  'have_unchecked',
  'desired_available',
  'piece_count',
  'piece_size',
  'seconds_downloading',
  'start_date',
  'date_created',
  'creator',
  'comment',
  'magnet_link',
  'files',
  'file_stats',
  'tracker_stats',
  'peers',
  'download_limit',
  'download_limited',
  'upload_limit',
  'upload_limited',
  'seed_ratio_mode',
  'seed_ratio_limit',
  'seed_idle_mode',
  'seed_idle_limit',
  'peer_limit',
  'honors_session_limits',
];

/// Libtransmission's names of the status codes, shown as the raw state.
const _statusNames = [
  'stopped',
  'check_wait',
  'check',
  'download_wait',
  'download',
  'seed_wait',
  'seed',
];

/// Wire values of the seeding limit modes.
const Map<SeedLimitMode, int> seedLimitModes = {
  SeedLimitMode.global: 0,
  SeedLimitMode.custom: 1,
  SeedLimitMode.unlimited: 2,
};

/// Wire values of the priorities.
const Map<TorrentPriority, int> priorities = {
  TorrentPriority.low: -1,
  TorrentPriority.normal: 0,
  TorrentPriority.high: 1,
};

/// Fields of the list.
final List<String> listFields = {...staticFields, ...dynamicFields}.toList();

/// Builds a list item from a torrent's fields.
///
/// [serverId] the server profile the torrent belongs to.
/// [fields] the torrent's snake_case fields.
DownloadItem itemOf(String serverId, Map<String, Object?> fields) {
  final code = _int(fields['status']);
  final status = _at(TorrentStatus.values, code) ?? .stopped;
  final problem = _at(TorrentProblem.values, _int(fields['error'])) ?? .none;
  final metadata = _double(fields['metadata_percent_complete'], 1);
  final hasMetadata = metadata >= 1;
  final percentDone = _double(fields['percent_done']);
  final sizeWhenDone = _int(fields['size_when_done']);
  final errorText = '${fields['error_string'] ?? ''}';
  final trackers = fields['trackers'];
  final firstTracker = trackers is List && trackers.isNotEmpty
      ? trackers.first
      : null;
  return DownloadItem(
    id: ItemId(serverId, '${fields['hash_string']}'),
    name: '${fields['name'] ?? ''}',
    state: _stateOf(status, problem, finished: _bool(fields['is_finished'])),
    rawState: '$code ${_at(_statusNames, code) ?? ''}'.trim(),
    progress: switch (status) {
      .verifying => _double(fields['recheck_progress']),
      _ when !hasMetadata => metadata,
      _ => percentDone,
    },
    sizeBytes: hasMetadata ? sizeWhenDone : null,
    doneBytes: hasMetadata
        ? sizeWhenDone - _int(fields['left_until_done'])
        : null,
    downloadRate: _int(fields['rate_download']),
    uploadRate: _int(fields['rate_upload']),
    eta: status == .downloading ? _duration(fields['eta']) : null,
    addedAt: _date(fields['added_date']),
    finishedAt: _date(fields['done_date']),
    savePath: fields['download_dir'] as String?,
    errorText: problem == .none || errorText.isEmpty ? null : errorText,
    labels: {...?(fields['labels'] as List?)?.cast<String>()},
    extras: TorrentExtras(
      infoHash: '${fields['hash_string']}',
      serverNumber: _int(fields['id']),
      status: status,
      problem: problem,
      totalBytes: hasMetadata ? _int(fields['total_size']) : null,
      metadataProgress: metadata,
      downloadedEverBytes: _int(fields['downloaded_ever']),
      uploadedEverBytes: _int(fields['uploaded_ever']),
      ratio: switch (_double(fields['upload_ratio'], -1)) {
        -2 => double.infinity,
        < 0 => null,
        final ratio => ratio,
      },
      peersConnected: _int(fields['peers_connected']),
      peersSendingToUs: _int(fields['peers_sending_to_us']),
      peersGettingFromUs: _int(fields['peers_getting_from_us']),
      webSeedsSendingToUs: _int(fields['webseeds_sending_to_us']),
      queuePosition: _int(fields['queue_position']),
      priority: _priorityOf(fields['bandwidth_priority']),
      isPrivate: _bool(fields['is_private']),
      isStalled: _bool(fields['is_stalled']),
      trackerHost: firstTracker is Map
          ? _hostOf(firstTracker['announce'])
          : null,
      seedingTime: Duration(seconds: _int(fields['seconds_seeding'])),
      lastActiveAt: _date(fields['activity_date']),
    ),
  );
}

/// Builds the details of a torrent from its fields.
///
/// [serverId] the server profile the torrent belongs to.
/// [fields] the torrent's snake_case fields, those of the list included.
/// [speedUnit] the bytes in the daemon's "kB" of speed limits.
TorrentDetails detailsOf(
  String serverId,
  Map<String, Object?> fields, {
  required int speedUnit,
}) {
  final files = _maps(fields['files']);
  final fileStats = _maps(fields['file_stats']);
  return TorrentDetails(
    item: itemOf(serverId, fields),
    files: [
      for (final (index, file) in files.indexed)
        TorrentFileEntry(
          index: index,
          path: '${file['name']}',
          sizeBytes: _int(file['length']),
          // A refresh of the files tab reads only the stats.
          doneBytes: _int(
            index < fileStats.length
                ? fileStats[index]['bytes_completed'] ?? file['bytes_completed']
                : file['bytes_completed'],
          ),
          wanted:
              index >= fileStats.length || _bool(fileStats[index]['wanted']),
          priority: index < fileStats.length
              ? _priorityOf(fileStats[index]['priority'])
              : .normal,
        ),
    ],
    trackers: [
      for (final tracker in _maps(fields['tracker_stats'])) _trackerOf(tracker),
    ],
    peers: [
      for (final peer in _maps(fields['peers']))
        TorrentPeer(
          address: '${peer['address']}',
          port: _int(peer['port']),
          client: '${peer['client_name'] ?? ''}',
          flags: '${peer['flag_str'] ?? ''}',
          progress: _double(peer['progress']),
          downloadRate: _int(peer['rate_to_client']),
          uploadRate: _int(peer['rate_to_peer']),
          isEncrypted: _bool(peer['is_encrypted']),
          isUtp: _bool(peer['is_utp']),
          isIncoming: _bool(peer['is_incoming']),
        ),
    ],
    options: TorrentOptions(
      downloadLimited: _bool(fields['download_limited']),
      downloadLimit: _int(fields['download_limit']) * speedUnit,
      uploadLimited: _bool(fields['upload_limited']),
      uploadLimit: _int(fields['upload_limit']) * speedUnit,
      ratioMode: _seedLimitModeOf(fields['seed_ratio_mode']),
      ratioLimit: _double(fields['seed_ratio_limit']),
      idleMode: _seedLimitModeOf(fields['seed_idle_mode']),
      idleLimit: Duration(minutes: _int(fields['seed_idle_limit'])),
      peerLimit: _int(fields['peer_limit']),
      priority: _priorityOf(fields['bandwidth_priority']),
      honorsSessionLimits: _bool(fields['honors_session_limits']),
      queuePosition: _int(fields['queue_position']),
      group: switch (fields['group']) {
        final String group => group,
        _ => null,
      },
      sequentialDownload: switch (fields['sequential_download']) {
        final bool sequential => sequential,
        _ => null,
      },
    ),
    corruptBytes: _int(fields['corrupt_ever']),
    verifiedBytes: _int(fields['have_valid']),
    uncheckedBytes: _int(fields['have_unchecked']),
    availableBytes: _int(fields['desired_available']),
    pieceCount: _int(fields['piece_count']),
    pieceSize: _int(fields['piece_size']),
    downloadingTime: Duration(seconds: _int(fields['seconds_downloading'])),
    startedAt: _date(fields['start_date']),
    createdAt: _date(fields['date_created']),
    creator: _text(fields['creator']),
    comment: _text(fields['comment']),
    magnetLink: _text(fields['magnet_link']),
  );
}

/// Returns the rows of a `torrent_get` answer in either format.
///
/// [torrents] the answer's `torrents`: objects, or a table whose first row
/// names the fields.
List<Map<String, Object?>> rowsOf(Object? torrents) {
  if (torrents is! List || torrents.isEmpty) return const [];
  final header = torrents.first;
  if (header is! List) return _maps(torrents);
  return [
    for (final row in torrents.skip(1).cast<List<Object?>>())
      {for (final (index, name) in header.indexed) '$name': row[index]},
  ];
}

/// A `torrent_get` answer in table format, its header read once.
final class TorrentTable {
  /// Reads an answer.
  ///
  /// [torrents] the answer's `torrents`, a table whose first row names the
  /// fields.
  factory(Object? torrents) {
    if (torrents is! List || torrents.isEmpty || torrents.first is! List) {
      return TorrentTable._(const {}, const []);
    }
    return TorrentTable._({
      for (final (index, name) in (torrents.first as List).indexed)
        '$name': index,
    }, torrents.skip(1).cast<List<Object?>>().toList());
  }

  new _(this._columns, this.rows)
    : _slots = [for (final name in _columns.keys) _slotOf[name]];

  final Map<String, int> _columns;

  // The slot of a row that each column fills, null for fields rows do not
  // keep.
  final List<int?> _slots;

  /// The rows, each in the order of the header.
  final List<List<Object?>> rows;

  /// Returns a field of a row, or null when the table lacks it.
  ///
  /// [row] one of [rows].
  /// [name] the field's snake_case name.
  Object? valueOf(List<Object?> row, String name) {
    final column = _columns[name];
    return column == null ? null : row[column];
  }

  /// Returns the daemon's number of the row's torrent.
  ///
  /// [row] one of [rows].
  int idOf(List<Object?> row) => (valueOf(row, 'id')! as num).toInt();
}

/// A torrent's fields of the list, in fixed slots instead of a map of its
/// own.
final class TorrentRow extends UnmodifiableMapBase<String, Object?> {
  final List<Object?> _values = List.filled(listFields.length, null);

  @override
  Object? operator [](Object? key) {
    final slot = _slotOf[key];
    return slot == null ? null : _values[slot];
  }

  @override
  Iterable<String> get keys => [
    for (final (slot, name) in listFields.indexed)
      if (_values[slot] != null) name,
  ];

  /// Copies a row of an answer into the slots, keeping fields it lacks.
  ///
  /// [table] the answer.
  /// [row] one of the table's rows.
  /// Returns whether any value changed.
  bool fill(TorrentTable table, List<Object?> row) {
    var changed = false;
    for (final (column, slot) in table._slots.indexed) {
      if (slot == null) continue;
      final value = row[column];
      // Labels and trackers decode into new lists on every answer.
      if (!_same(_values[slot], value)) {
        _values[slot] = value;
        changed = true;
      }
    }
    return changed;
  }
}

final List<String> _rowFields = {...staticFields, ...dynamicFields}.toList();

final Map<String, int> _slotOf = {
  for (final (slot, name) in _rowFields.indexed) name: slot,
};

// A complete torrent the user stopped is stopped; only one that reached its
// seeding limit is finished.
ItemState _stateOf(
  TorrentStatus status,
  TorrentProblem problem, {
  required bool finished,
}) {
  if (problem == .trackerError || problem == .localError) return .error;
  return switch (status) {
    .stopped => finished ? .finished : .stopped,
    .queuedToVerify || .queuedToDownload || .queuedToSeed => .queued,
    .verifying => .verifying,
    .downloading => .downloading,
    .seeding => .seeding,
  };
}

TorrentTracker _trackerOf(Map<String, Object?> tracker) {
  final announced = _bool(tracker['has_announced']);
  final activity = _at(TrackerActivity.values, _int(tracker['announce_state']));
  return TorrentTracker(
    id: _int(tracker['id']),
    tier: _int(tracker['tier']),
    announce: '${tracker['announce']}',
    host: _hostOf(tracker['announce']) ?? '',
    activity: activity ?? .inactive,
    isBackup: _bool(tracker['is_backup']),
    lastAnnounceSucceeded: announced
        ? _bool(tracker['last_announce_succeeded'])
        : null,
    lastAnnounceResult: announced
        ? _text(tracker['last_announce_result'])
        : null,
    lastAnnounceAt: _date(tracker['last_announce_time']),
    nextAnnounceAt: activity == .waiting
        ? _date(tracker['next_announce_time'])
        : null,
    seeders: _count(tracker['seeder_count']),
    leechers: _count(tracker['leecher_count']),
    downloads: _count(tracker['download_count']),
  );
}

TorrentPriority _priorityOf(Object? value) => switch (_int(value)) {
  < 0 => .low,
  > 0 => .high,
  _ => .normal,
};

SeedLimitMode _seedLimitModeOf(Object? value) => switch (_int(value)) {
  1 => .custom,
  2 => .unlimited,
  _ => .global,
};

String? _hostOf(Object? url) {
  final host = Uri.tryParse('${url ?? ''}')?.host;
  return host == null || host.isEmpty ? null : host;
}

T? _at<T>(List<T> values, int index) =>
    index >= 0 && index < values.length ? values[index] : null;

List<Map<String, Object?>> _maps(Object? value) => [
  if (value is List)
    for (final item in value)
      if (item is Map<String, Object?>) item,
];

// Numbers come as integers or doubles depending on the version, and flags
// as booleans or 0/1.
int _int(Object? value) => value is num ? value.toInt() : 0;

double _double(Object? value, [double fallback = 0]) =>
    value is num ? value.toDouble() : fallback;

bool _bool(Object? value) => value == true || value == 1;

int? _count(Object? value) => value is num && value >= 0 ? value.toInt() : null;

String? _text(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

DateTime? _date(Object? seconds) => seconds is num && seconds > 0
    ? DateTime.fromMillisecondsSinceEpoch(seconds.toInt() * 1000, isUtc: true)
    : null;

Duration? _duration(Object? seconds) =>
    seconds is num && seconds >= 0 ? Duration(seconds: seconds.toInt()) : null;

bool _same(Object? a, Object? b) =>
    a == b ||
    (a is List && b is List && const DeepCollectionEquality().equals(a, b));
