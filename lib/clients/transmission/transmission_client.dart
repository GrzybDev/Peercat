import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:meta/meta.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/transmission/daemon_options.dart';
import 'package:peercat/clients/transmission/torrent_fields.dart';
import 'package:peercat/clients/transmission/transmission_rpc.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/domain/server_settings.dart';

/// A Transmission daemon, version 3.00 or newer, in either RPC dialect.
///
/// [connect] tries the addresses in order; the first that answers carries
/// every later request.
final class TransmissionClient
    implements
        DownloadClient,
        SettingsSource,
        PortTestSource,
        FreeSpaceSource,
        MagnetLinkSource {
  /// Creates the client; [connect] must succeed before anything else.
  ///
  /// [serverId] the id of the server profile.
  /// [_connection] how to reach the daemon.
  /// [_password] the password for HTTP authentication, if any.
  /// [_onRoute] hears each address tried as the client connects.
  /// [_adapter] replaces the HTTP transport, for tests.
  /// [_clock] tells the time, which decides when to fetch the full list;
  /// tests replace it.
  new({
    required this.serverId,
    required this._connection,
    this._password,
    this._onRoute,
    @visibleForTesting this._adapter,
    @visibleForTesting this._clock = DateTime.now,
  });

  // Semantic RPC versions as major * 10^6 + minor * 10^3 + patch.
  static const _v300 = 5002000;
  static const _v400 = 5003000;
  static const _v410Beta = 5004000;

  // The daemon fetches a blocklist and asks a server about its port before
  // it answers.
  static const _blocklistWait = Duration(minutes: 3);
  static const _portTestWait = Duration(minutes: 1);

  // "recently_active" covers 60 s, so a longer gap could miss removals.
  static const _deltaWindow = Duration(seconds: 45);

  // A list of every torrent's changing fields catches what recently_active
  // missed, and which torrents went away.
  static const _sweep = Duration(seconds: 60);

  // The fields that rarely change follow a torrent's edit date; reading them
  // all now and then catches changes that did not move it.
  static const _staticSweep = Duration(minutes: 15);

  // In the tray, a short list of every torrent catches what the deltas
  // missed, without the cost of a full one.
  static const _hiddenSweep = Duration(minutes: 5);
  static const _sessionRefresh = Duration(seconds: 30);

  // What the tray and notifications need; rows carry no hash and are matched
  // by id.
  static const _hiddenFields = [
    'id',
    'status',
    'error',
    'error_string',
    'percent_done',
    'rate_download',
    'rate_upload',
    'eta',
    'left_until_done',
    'is_finished',
    'done_date',
    'edit_date',
  ];

  // A first list in the tray or in a check in the background names the
  // torrents and leaves what only screens show for a list on screen.
  static const List<String> _hiddenLoadFields = [
    'hash_string',
    'name',
    ..._hiddenFields,
  ];

  // Details read with the overview: everything but the files and the peers,
  // which can run to thousands. The trackers stay, as the overview shows
  // the swarm they count and the next announce.
  static final List<String> _overviewFields = [
    for (final field in detailFields)
      if (!const {'files', 'file_stats', 'peers'}.contains(field)) field,
  ];

  // Earlier details, from which a refresh of one part is completed; a few,
  // as one torrent can list thousands of files.
  static const _keptDetails = 4;

  // Above the 30 s between polls in the tray, so that polls share one
  // connection, and below the 50 s after which the daemon's libevent closes
  // it, so that the daemon never closes one as a request sets out on it.
  static const _idleTimeout = Duration(seconds: 40);

  static const _sessionFields = [
    'download_dir',
    'speed_limit_down',
    'speed_limit_down_enabled',
    'speed_limit_up',
    'speed_limit_up_enabled',
    'alt_speed_enabled',
    'alt_speed_down',
    'alt_speed_up',
    'units',
  ];

  /// The id of the server profile.
  final String serverId;

  final TransmissionConnection _connection;
  final String? _password;
  final RouteListener? _onRoute;
  final HttpClientAdapter? _adapter;
  final DateTime Function() _clock;

  TransmissionRpc? _connected;
  int _version = 0;
  Map<String, Object?> _session = const {};
  DateTime? _sessionAt;
  int? _freeBytes;
  DateTime? _lastPollAt;
  DateTime? _lastSweepAt;
  DateTime? _lastStaticAt;
  DateTime? _lastHiddenSweepAt;
  PollScope? _lastScope;
  int _handshakesSeen = 0;
  int? _secondsActive;

  // Keyed by info hash because the daemon renumbers torrents on restart.
  final _torrents = <String, TorrentRow>{};
  final _hashes = <int, String>{};
  // Built again only when a row changes, so an unchanged torrent keeps its
  // item from poll to poll.
  final _items = <String, DownloadItem>{};
  final _details = <String, Map<String, Object?>>{};

  TransmissionRpc get _rpc =>
      _connected ?? (throw StateError('connect() has not succeeded'));

  int get _speedUnit =>
      ((_session['units'] as Map?)?['speed_bytes'] as num?)?.toInt() ?? 1000;

  @override
  Future<ServerInfo> connect() async {
    await close();
    ClientFailure failure = const Unreachable('No address');
    for (final address in _connection.addresses) {
      final http = ServerHttp(
        baseUri: address,
        idleTimeout: _idleTimeout,
        username: _connection.username,
        password: _password,
        pinnedCertificate: _connection.pinnedCertificate,
      );
      if (_adapter case final adapter?) http.dio.httpClientAdapter = adapter;
      final rpc = TransmissionRpc(http);
      _onRoute?.call('$address', .trying);
      try {
        final info = _start(rpc, await rpc.negotiate(_sessionFields), address);
        _onRoute?.call('$address', .answered);
        return info;
      } on ClientFailure catch (error) {
        rpc.close();
        _onRoute?.call('$address', .failed);
        if (error is! Unreachable && error is! TimedOut) rethrow;
        failure = error;
      }
    }
    throw failure;
  }

  @override
  Future<Snapshot> poll({PollScope scope = .front}) async {
    final rpc = _rpc;
    final now = _clock();
    final hidden = scope == .hidden;
    final handshakes = rpc.handshakes;
    final lastPollAt = _lastPollAt;
    bool due(DateTime? last, Duration every) =>
        last == null || now.difference(last) >= every;
    final gap = lastPollAt == null || now.difference(lastPollAt) > _deltaWindow;
    final load =
        lastPollAt == null ||
        handshakes != _handshakesSeen ||
        (!hidden && (gap || due(_lastStaticAt, _staticSweep)));
    final sweep =
        !load &&
        (hidden
            ? gap || due(_lastHiddenSweepAt, _hiddenSweep)
            // Hidden polls left the front's fields behind.
            : _lastScope == .hidden || due(_lastSweepAt, _sweep));
    final refreshSession = due(_sessionAt, _sessionRefresh);
    final folder = _session['download_dir'];
    final calls = <RpcCall>[
      (
        'torrent_get',
        {
          if (!load && !sweep) 'ids': 'recently_active',
          'fields': load
              ? hidden
                    ? _hiddenLoadFields
                    : {...staticFields, ...dynamicFields}.toList()
              : hidden
              ? _hiddenFields
              : dynamicFields,
          'format': 'table',
        },
      ),
      ('session_stats', const {}),
      if (refreshSession && !hidden)
        ('session_get', {'fields': _sessionFields}),
      if (refreshSession && folder is String) ('free_space', {'path': folder}),
    ];
    final results = await rpc.sendAll(
      calls,
      // A download folder that does not exist leaves the free space unknown.
      optional: {if (calls.last.$1 == 'free_space') calls.length - 1},
    );
    final table = TorrentTable(results[0]['torrents']);
    if (load) {
      _replaceAll(table);
      _lastStaticAt = hidden ? null : now;
    } else {
      await _reload(
        _merge(table, complete: sweep, removed: results[0]['removed']),
      );
    }
    if (load || sweep) {
      hidden ? _lastHiddenSweepAt = now : _lastSweepAt = now;
    }
    if (refreshSession) {
      _sessionAt = now;
      if (!hidden) _session = results[2];
      if (calls.last.$1 == 'free_space') {
        final bytes = results.last['size_bytes'];
        _freeBytes = bytes is num && bytes >= 0 ? bytes.toInt() : null;
      }
    }
    _lastPollAt = now;
    _lastScope = scope;
    _handshakesSeen = handshakes;
    // A daemon that restarted behind a proxy that hides its 409 shows it by a
    // shorter time running, and may have renumbered its torrents.
    final running = _intIn(results[1]['current_stats'], 'seconds_active');
    // A new session id during this poll already makes the next one reload.
    final restarted =
        !load &&
        rpc.handshakes == handshakes &&
        running != null &&
        _secondsActive != null &&
        running < _secondsActive!;
    _secondsActive = running;
    if (restarted) {
      _lastPollAt = null;
      return await poll(scope: scope);
    }
    return Snapshot(
      items: [
        for (final MapEntry(key: hash, value: row) in _torrents.entries)
          _items[hash] ??= itemOf(serverId, row),
      ],
      stats: _statsOf(results[1]),
    );
  }

  @override
  Future<TorrentDetails> details(ItemId id, {DetailsScope scope = .all}) async {
    final hash = id.nativeId;
    final earlier = _details.remove(hash);
    // 3.00 answers fields it does not know with 0, so ask only for those the
    // version has.
    final versioned = [
      if (_version >= _v400) 'group',
      if (_version >= _v410Beta) 'sequential_download',
    ];
    final fields = switch (earlier == null ? DetailsScope.all : scope) {
      .all => {
        ...staticFields,
        ...dynamicFields,
        ...detailFields,
        ...versioned,
      },
      .overview => {...dynamicFields, ..._overviewFields, ...versioned},
      .files => {'id', 'file_stats'},
      .trackers => {'id', 'tracker_stats'},
      .peers => {'id', 'peers'},
    };
    final fresh = await _fieldsOf(id, fields);
    final merged = {...?_torrents[hash], ...?earlier, ...fresh};
    _details[hash] = merged;
    while (_details.length > _keptDetails) {
      _details.remove(_details.keys.first);
    }
    return detailsOf(serverId, merged, speedUnit: _speedUnit);
  }

  @override
  Future<Map<ItemId, String>> magnetLinks(List<ItemId> ids) async {
    final result = await _rpc.send('torrent_get', {
      'ids': [for (final id in ids) id.nativeId],
      'fields': const ['hash_string', 'magnet_link'],
    });
    return {
      for (final row in rowsOf(result['torrents']))
        if (row['magnet_link'] case final String link)
          ItemId(serverId, '${row['hash_string']}'): link,
    };
  }

  // Async, so that a refused command fails the future instead of throwing.
  @override
  Future<void> execute(ClientCommand command) async => await switch (command) {
    StartItems(:final ids, :final force) => _act(
      force ? 'torrent_start_now' : 'torrent_start',
      ids,
    ),
    StopItems(:final ids) => _act('torrent_stop', ids),
    RemoveItems(:final ids, :final deleteData) => _act('torrent_remove', ids, {
      'delete_local_data': deleteData,
    }),
    VerifyItems(:final ids) => _act('torrent_verify', ids),
    ReannounceItems(:final ids) => _act('torrent_reannounce', ids),
    MoveInQueue(:final ids, :final move) => _act(
      'queue_move_${move.name}',
      ids,
    ),
    SetLabels(:final ids, :final labels) => _act('torrent_set', ids, {
      'labels': [...labels],
    }),
    SetLocation(:final ids, :final path, :final moveData) => _act(
      'torrent_set_location',
      ids,
      {'location': path, 'move': moveData},
    ),
    RenameItem(:final id, :final name) => _renameTorrent(id, name),
    RenameTorrentPath(:final id, :final path, :final name) => _act(
      'torrent_rename_path',
      [id],
      {'path': path, 'name': name},
    ),
    SetFilesWanted(:final id, :final files, :final wanted) => _act(
      'torrent_set',
      [id],
      {wanted ? 'files_wanted' : 'files_unwanted': files},
    ),
    SetFilesPriority(:final id, :final files, :final priority) => _act(
      'torrent_set',
      [id],
      {'priority_${priority.name}': files},
    ),
    final SetTorrentOptions options => _setOptions(options),
    AddTrackers(:final id, :final announceUrls) => _addTrackers(
      id,
      announceUrls,
    ),
    RemoveTrackers(:final id, :final trackerIds) => _removeTrackers(
      id,
      trackerIds,
    ),
    ReplaceTracker(:final id, :final trackerId, :final announceUrl) =>
      _replaceTracker(id, trackerId, announceUrl),
    SetGlobalSpeedLimits(
      :final downloadBytesPerSecond,
      :final uploadBytesPerSecond,
    ) =>
      _setSession({
        'speed_limit_down_enabled': downloadBytesPerSecond != null,
        if (downloadBytesPerSecond != null)
          'speed_limit_down': _kilo(downloadBytesPerSecond),
        'speed_limit_up_enabled': uploadBytesPerSecond != null,
        if (uploadBytesPerSecond != null)
          'speed_limit_up': _kilo(uploadBytesPerSecond),
      }),
    SetAlternativeSpeed(:final enabled) => _setSession({
      'alt_speed_enabled': enabled,
    }),
    SetDaemonOptions(:final options) => _setSession(
      daemonValues(options, jsonRpc: _rpc.jsonRpc, speedUnit: _speedUnit),
    ),
    UpdateBlocklist() => _rpc.send(
      'blocklist_update',
      const {},
      _blocklistWait,
    ),
    ControlDownloads(:final control) => _controlAll(control),
    LinksCommand() => throw const Unsupported(.links),
    MoveToDownloadList() => throw const Unsupported(.linkGrabber),
    SolveCaptcha() || SkipCaptcha() => throw const Unsupported(.captchas),
    AnswerDialog() => throw const Unsupported(.dialogs),
    SetJDownloaderOptions() ||
    AddPremiumAccount() ||
    AccountsCommand() ||
    ChangeAccountLogin() ||
    ReconnectNow() => throw const Unsupported(.accounts),
  };

  @override
  Future<DaemonSettings> settings() async {
    final session = await _rpc.send('session_get', {
      'fields': daemonFields(since400: _version >= _v400),
    });
    return daemonSettingsOf(
      session,
      jsonRpc: _rpc.jsonRpc,
      speedUnit: _speedUnit,
    );
  }

  @override
  Future<int?> freeSpaceAt(String path) async {
    try {
      final result = await _rpc.send('free_space', {'path': path});
      final bytes = result['size_bytes'];
      return bytes is num && bytes >= 0 ? bytes.toInt() : null;
    } on ServerError {
      return null;
    }
  }

  // Before 4.1 the daemon tests over whichever protocol its system picks.
  @override
  Future<PortCheck> testPort({required bool ipv6}) async {
    final chooses = _version >= _v410Beta;
    if (ipv6 && !chooses) return .unknown;
    try {
      final result = await _rpc.send('port_test', {
        if (chooses) 'ip_protocol': ipv6 ? 'ipv6' : 'ipv4',
      }, _portTestWait);
      return result['port_is_open'] == true ? .open : .closed;
    } on ServerError {
      // The daemon reports failure when it has no address of that kind.
      return .unknown;
    }
  }

  @override
  Future<AddResult> add(AddRequest request) async {
    final source = switch (request) {
      AddMagnet(:final magnet) => {'filename': magnet.toString()},
      AddTorrentFile(:final metainfo, :final unwantedFiles) => {
        'metainfo': base64Encode(metainfo),
        if (unwantedFiles.isNotEmpty)
          'files_unwanted': [...unwantedFiles]..sort(),
      },
      AddLinks() => throw const Unsupported(Capability.addLinks),
      AddContainer() => throw const Unsupported(Capability.addContainers),
    };
    final labels = [...request.labels];
    final labelsOnAdd = _version >= _v400;
    final torrent = request as AddTorrent;
    final result = await _rpc.send('torrent_add', {
      ...source,
      'download_dir': ?request.destination,
      'paused': request.startPaused,
      if (labelsOnAdd && labels.isNotEmpty) 'labels': labels,
      if (torrent.priority case final priority?)
        'bandwidth_priority': priorities[priority],
      'peer_limit': ?torrent.peerLimit,
    });
    final added = result['torrent_added'];
    final answer = added ?? result['torrent_duplicate'];
    if (answer is! Map) throw const ProtocolError('No torrent in the answer');
    final id = ItemId(serverId, '${answer['hash_string']}');
    if (added != null && !labelsOnAdd && labels.isNotEmpty) {
      await _act('torrent_set', [id], {'labels': labels});
    }
    if (added != null && torrent.queueFirst) {
      await _act('queue_move_top', [id]);
    }
    return AddResult(id: id, duplicate: added == null);
  }

  @override
  Future<void> close() async {
    _connected?.close();
    _connected = null;
  }

  ServerInfo _start(
    TransmissionRpc rpc,
    Map<String, Object?> session,
    Uri address,
  ) {
    final version = _versionOf(session);
    if (version < _v300) {
      throw ServerError(
        'Transmission ${session['version']} is older than 3.00',
      );
    }
    _connected = rpc;
    _version = version;
    _session = session;
    // The first poll reads the session again, together with the free space.
    _sessionAt = null;
    _lastPollAt = null;
    _lastScope = null;
    _secondsActive = null;
    _handshakesSeen = rpc.handshakes;
    _torrents.clear();
    _hashes.clear();
    _items.clear();
    _details.clear();
    return ServerInfo(
      kind: .transmission,
      version: '${session['version']}',
      capabilities: {
        .startStop,
        .forceStart,
        .remove,
        .removeWithData,
        .verify,
        .reannounce,
        .queueMove,
        .labels,
        .setLocation,
        .rename,
        .files,
        .trackers,
        .peers,
        .itemSpeedLimits,
        .seedLimits,
        .globalSpeedLimits,
        .alternativeSpeed,
        .serverSettings,
        .freeSpace,
        .addMagnet,
        .addTorrentFile,
        .globalStartStop,
        if (version >= _v400) .bandwidthGroups,
        if (version >= _v410Beta) .sequentialDownload,
      },
      route: '$address',
    );
  }

  // 3.00 reports no semantic version; its RPC version 16 is 5.2.0.
  static int _versionOf(Map<String, Object?> session) {
    final semver = session['rpc_version_semver'];
    if (semver is! String) return session['rpc_version'] == 16 ? _v300 : 0;
    final parts = [for (final part in semver.split('.')) int.tryParse(part)];
    if (parts.length != 3 || parts.contains(null)) return 0;
    return parts[0]! * 1000000 + parts[1]! * 1000 + parts[2]!;
  }

  void _replaceAll(TorrentTable table) {
    _torrents.clear();
    _hashes.clear();
    _items.clear();
    for (final row in table.rows) {
      final hash = '${table.valueOf(row, 'hash_string')}';
      _hashes[table.idOf(row)] = hash;
      _fill(hash, table, row);
    }
  }

  void _fill(String hash, TorrentTable table, List<Object?> row) {
    if ((_torrents[hash] ??= TorrentRow()).fill(table, row)) {
      _items.remove(hash);
    }
  }

  // Front rows carry their hash; hidden rows are matched by id. Returns the
  // torrents whose fields that rarely change are out of date, by hash, and
  // those not known at all, by id.
  ({List<String> edited, List<int> unknown}) _merge(
    TorrentTable table, {
    required bool complete,
    required Object? removed,
  }) {
    for (final id in removed is List ? removed : const []) {
      final hash = _hashes.remove(id);
      _torrents.remove(hash);
      _items.remove(hash);
    }
    final seen = <String>{};
    final edited = <String>[];
    final unknown = <int>[];
    for (final row in table.rows) {
      final id = table.idOf(row);
      final hash = table.valueOf(row, 'hash_string') as String? ?? _hashes[id];
      if (hash == null) {
        unknown.add(id);
        continue;
      }
      seen.add(hash);
      final cached = _torrents[hash];
      if (cached == null ||
          cached['edit_date'] != table.valueOf(row, 'edit_date')) {
        edited.add(hash);
      }
      _hashes[id] = hash;
      _fill(hash, table, row);
    }
    // A list of every torrent also tells which ones went away.
    if (complete) {
      _torrents.removeWhere((hash, _) => !seen.contains(hash));
      _hashes.removeWhere((_, hash) => !seen.contains(hash));
      _items.removeWhere((hash, _) => !seen.contains(hash));
    }
    return (edited: edited, unknown: unknown);
  }

  Future<void> _reload(({List<String> edited, List<int> unknown}) stale) async {
    final calls = <RpcCall>[
      if (stale.edited.isNotEmpty)
        (
          'torrent_get',
          {'ids': stale.edited, 'fields': staticFields, 'format': 'table'},
        ),
      if (stale.unknown.isNotEmpty)
        (
          'torrent_get',
          {
            'ids': stale.unknown,
            'fields': {...staticFields, ...dynamicFields}.toList(),
            'format': 'table',
          },
        ),
    ];
    if (calls.isEmpty) return;
    for (final result in await _rpc.sendAll(calls)) {
      final table = TorrentTable(result['torrents']);
      for (final row in table.rows) {
        final hash = '${table.valueOf(row, 'hash_string')}';
        _hashes[table.idOf(row)] = hash;
        _fill(hash, table, row);
      }
    }
  }

  static int? _intIn(Object? map, String key) =>
      map is Map ? (map[key] as num?)?.toInt() : null;

  ServerStats _statsOf(Map<String, Object?> stats) {
    final alternative = _session['alt_speed_enabled'] == true;
    int? limit(String direction, {required bool slow}) {
      final key = slow ? 'alt_speed_$direction' : 'speed_limit_$direction';
      final enabled = slow || _session['${key}_enabled'] == true;
      final value = _session[key];
      return enabled && value is num ? value.toInt() * _speedUnit : null;
    }

    return ServerStats(
      downloadRate: (stats['download_speed'] as num?)?.toInt() ?? 0,
      uploadRate: (stats['upload_speed'] as num?)?.toInt() ?? 0,
      downloadLimit: limit('down', slow: alternative),
      uploadLimit: limit('up', slow: alternative),
      normalDownloadLimit: limit('down', slow: false),
      normalUploadLimit: limit('up', slow: false),
      alternativeSpeed: alternative,
      freeBytes: _freeBytes,
      sessionTotals: _totalsOf(stats['current_stats']),
      allTimeTotals: _totalsOf(stats['cumulative_stats']),
    );
  }

  static TransferTotals? _totalsOf(Object? totals) {
    if (totals is! Map<String, Object?>) return null;
    int number(String key) => (totals[key] as num?)?.toInt() ?? 0;
    return TransferTotals(
      downloadedBytes: number('downloaded_bytes'),
      uploadedBytes: number('uploaded_bytes'),
      filesAdded: number('files_added'),
      active: Duration(seconds: number('seconds_active')),
      starts: number('session_count'),
    );
  }

  Future<Map<String, Object?>> _fieldsOf(ItemId id, Set<String> fields) async {
    final result = await _rpc.send('torrent_get', {
      'ids': [id.nativeId],
      'fields': fields.toList(),
    });
    final rows = rowsOf(result['torrents']);
    if (rows.isEmpty) throw ServerError('No torrent ${id.nativeId}');
    return rows.single;
  }

  Future<void> _act(
    String method,
    List<ItemId> ids, [
    Map<String, Object?> params = const {},
  ]) async {
    assert(ids.isNotEmpty, 'Transmission treats no ids as every torrent');
    await _rpc.send(method, {
      'ids': [for (final id in ids) id.nativeId],
      ...params,
    });
  }

  Future<void> _setSession(Map<String, Object?> settings) async {
    await _rpc.send('session_set', settings);
    _sessionAt = null;
  }

  Future<void> _renameTorrent(ItemId id, String name) async {
    final fields = await _fieldsOf(id, {'name'});
    await _act(
      'torrent_rename_path',
      [id],
      {'path': fields['name'], 'name': name},
    );
  }

  // Transmission has no pause that keeps connections, so pausing stops.
  Future<void> _controlAll(DownloadsControl control) async {
    final result = await _rpc.send('torrent_get', {
      'fields': ['hash_string'],
    });
    final ids = [
      for (final row in rowsOf(result['torrents']))
        ItemId(serverId, '${row['hash_string']}'),
    ];
    if (ids.isEmpty) return;
    await _act(control == .start ? 'torrent_start' : 'torrent_stop', ids);
  }

  Future<void> _setOptions(SetTorrentOptions options) async {
    if (options.group != null && _version < _v400) {
      throw const Unsupported(Capability.bandwidthGroups);
    }
    if (options.sequentialDownload != null && _version < _v410Beta) {
      throw const Unsupported(Capability.sequentialDownload);
    }
    final params = {
      'download_limited': ?options.downloadLimited,
      if (options.downloadLimit case final limit?)
        'download_limit': _kilo(limit),
      'upload_limited': ?options.uploadLimited,
      if (options.uploadLimit case final limit?) 'upload_limit': _kilo(limit),
      if (options.ratioMode case final mode?)
        'seed_ratio_mode': seedLimitModes[mode],
      'seed_ratio_limit': ?options.ratioLimit,
      if (options.idleMode case final mode?)
        'seed_idle_mode': seedLimitModes[mode],
      if (options.idleLimit case final limit?)
        'seed_idle_limit': limit.inMinutes,
      'peer_limit': ?options.peerLimit,
      if (options.priority case final priority?)
        'bandwidth_priority': priorities[priority],
      'honors_session_limits': ?options.honorsSessionLimits,
      'queue_position': ?options.queuePosition,
      'group': ?options.group,
      'sequential_download': ?options.sequentialDownload,
    };
    if (params.isNotEmpty) await _act('torrent_set', options.ids, params);
  }

  Future<void> _addTrackers(ItemId id, List<String> urls) {
    if (_version < _v400) {
      return _act('torrent_set', [id], {'tracker_add': urls});
    }
    return _editTrackerList(id, (trackers) {
      final last = trackers.map((tracker) => tracker.tier).fold(-1, max);
      return [
        ...trackers,
        for (final (index, url) in urls.indexed)
          (id: -1, tier: last + 1 + index, announce: url),
      ];
    });
  }

  Future<void> _removeTrackers(ItemId id, List<int> trackerIds) {
    // 3.00 takes positions in the tracker list, which its ids are.
    if (_version < _v400) {
      return _act('torrent_set', [id], {'tracker_remove': trackerIds});
    }
    return _editTrackerList(
      id,
      (trackers) => [
        for (final tracker in trackers)
          if (!trackerIds.contains(tracker.id)) tracker,
      ],
    );
  }

  Future<void> _replaceTracker(ItemId id, int trackerId, String url) {
    if (_version < _v400) {
      return _act(
        'torrent_set',
        [id],
        {
          'tracker_replace': [trackerId, url],
        },
      );
    }
    return _editTrackerList(
      id,
      (trackers) => [
        for (final tracker in trackers)
          if (tracker.id == trackerId)
            (id: tracker.id, tier: tracker.tier, announce: url)
          else
            tracker,
      ],
    );
  }

  // The tracker list is text: one URL per line, tiers apart by a blank line.
  Future<void> _editTrackerList(
    ItemId id,
    List<_Tracker> Function(List<_Tracker> trackers) edit,
  ) async {
    final fields = await _fieldsOf(id, {'trackers'});
    final trackers = [
      for (final tracker in (fields['trackers'] as List?) ?? const [])
        if (tracker is Map)
          (
            id: (tracker['id'] as num).toInt(),
            tier: (tracker['tier'] as num).toInt(),
            announce: '${tracker['announce']}',
          ),
    ];
    final tiers = <int, List<String>>{};
    for (final tracker in edit(trackers)) {
      (tiers[tracker.tier] ??= []).add(tracker.announce);
    }
    final text = [
      for (final tier in tiers.keys.toList()..sort()) tiers[tier]!.join('\n'),
    ].join('\n\n');
    await _act('torrent_set', [id], {'tracker_list': text});
  }

  int _kilo(int bytesPerSecond) => daemonSpeed(bytesPerSecond, _speedUnit);
}

typedef _Tracker = ({int id, int tier, String announce});
