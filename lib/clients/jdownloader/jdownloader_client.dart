import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_local_transport.dart';
import 'package:peercat/clients/jdownloader/jdownloader_mapping.dart';
import 'package:peercat/clients/jdownloader/jdownloader_transport.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_secrets.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_transport.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';

/// A JDownloader 2, reached through My.JDownloader or its local API.
///
/// Items are the packages of the download list.
final class JDownloaderClient implements DownloadClient {
  /// Creates a client that calls JDownloader through a transport.
  ///
  /// [serverId] the id of the server profile, for the ids of items.
  /// [transport] how calls reach JDownloader.
  /// [clock] tells the time, for countdowns; tests replace it.
  new(this.serverId, JdTransport transport, {DateTime Function()? clock})
    : _transport = transport,
      _clock = clock ?? DateTime.now;

  /// Creates a client for a device of a My.JDownloader account.
  ///
  /// [serverId] the id of the server profile.
  /// [connection] the account's device.
  /// [secrets] the account's stored secrets.
  /// [onSecretsChanged] receives the secrets of each renewed session, to
  /// store them.
  factory myJDownloader({
    required String serverId,
    required MyJDownloaderConnection connection,
    required MyJDownloaderSecrets secrets,
    void Function(MyJDownloaderSecrets secrets)? onSecretsChanged,
  }) => JDownloaderClient(
    serverId,
    MyJDownloaderTransport(
      MyJDownloaderSession(secrets, onSecretsChanged: onSecretsChanged),
      connection.deviceId,
      preferDirect: connection.preferDirect,
    ),
  );

  /// Creates a client for JDownloader's local API.
  ///
  /// [serverId] the id of the server profile.
  /// [connection] the API's address.
  /// [password] the password for an authenticating proxy, if any.
  factory local({
    required String serverId,
    required JDownloaderLocalConnection connection,
    String? password,
  }) => JDownloaderClient(
    serverId,
    JdLocalTransport(
      ServerHttp(
        baseUri: connection.address,
        username: connection.username,
        password: password,
        pinnedCertificate: connection.pinnedCertificate,
      ),
    ),
  );

  static const _downloads = '/downloadsV2';
  static const _generalSettings = 'org.jdownloader.settings.GeneralSettings';

  // Pages keep a relay answer small enough, as each link with its status
  // takes up to a kilobyte.
  static const _page = 500;
  static const _freeSpaceAge = Duration(minutes: 1);

  static const Set<Capability> _capabilities = {Capability.freeSpace};

  /// The id of the server profile.
  final String serverId;

  final JdTransport _transport;
  final DateTime Function() _clock;
  var _structure = -1;
  final _links = <int, List<HosterLink>>{};
  final _seenPackages = <int, String>{};
  String? _downloadFolder;
  ({DateTime at, int? bytes})? _freeSpace;

  @override
  Future<ServerInfo> connect() async {
    final [core, revision, folder] = await Future.wait([
      _call('/jd/getCoreRevision'),
      _call('/jd/version'),
      _call('/config/get', [_generalSettings, null, 'DefaultDownloadFolder']),
    ]);
    _downloadFolder = folder is String ? folder : null;
    _structure = -1;
    return ServerInfo(
      kind: .jdownloader,
      version: '${core is int && core > 0 ? core : revision}',
      capabilities: _capabilities,
      route: _transport.route,
    );
  }

  @override
  Future<Snapshot> poll() async {
    final now = _clock();
    final [status, counter, packages] = await Future.wait([
      _call('/toolbar/getStatus'),
      _call('$_downloads/getStructureChangeCounter', [_structure]),
      _call('$_downloads/queryPackages', [packageFields]),
    ]);
    final restructured = counter is int && counter != -1;
    final list = _maps(packages);
    final changed = [
      for (final package in list)
        if (restructured || _hasChanged(package)) _uuidOf(package),
    ];
    if (changed.isNotEmpty) {
      await _refreshLinks(restructured ? null : changed, now);
    }
    if (restructured) _structure = counter;
    _forgetPackagesBut({for (final package in list) _uuidOf(package)});
    for (final package in list) {
      _seenPackages[_uuidOf(package)] = jsonEncode(package);
    }
    final toolbar = status is Map<String, Object?>
        ? status
        : const <String, Object?>{};
    final limit = toolbar['limitspeed'];
    return Snapshot(
      items: [
        for (final package in list)
          packageOf(
            package,
            _links[_uuidOf(package)] ?? const [],
            serverId: serverId,
          ),
      ],
      stats: ServerStats(
        downloadRate: switch (toolbar['speed']) {
          final int speed => speed,
          _ => 0,
        },
        downloadLimit: toolbar['limit'] == true && limit is int && limit > 0
            ? limit
            : null,
        freeBytes: await _freeBytes(now),
        downloadsState: toolbar['pause'] == true
            ? .paused
            : toolbar['state'] == 'RUNNING'
            ? .running
            : .stopped,
      ),
    );
  }

  @override
  Future<ItemDetails> details(ItemId id) async {
    final package = _intOf(id);
    final now = _clock();
    final [packages, links] = await Future.wait([
      _call('$_downloads/queryPackages', [
        {
          ...packageFields,
          'packageUUIDs': [package],
        },
      ]),
      _queryLinks('$_downloads/queryLinks', {
        ...linkFields,
        'url': true,
        'packageUUIDs': [package],
      }),
    ]);
    final json = _maps(packages).firstOrNull;
    if (json == null) throw ServerError('No package ${id.nativeId}');
    return PackageDetails(
      item: packageOf(json, [
        for (final link in links! as List<Map<String, Object?>>)
          linkOf(link, serverId: serverId, now: now),
      ], serverId: serverId),
    );
  }

  @override
  Future<void> execute(ClientCommand command) async {
    switch (command) {
      case StartItems() || StopItems():
        throw const Unsupported(.startStop);
      case RemoveItems():
        throw const Unsupported(.remove);
      case MoveInQueue():
        throw const Unsupported(.queueMove);
      case SetLocation():
        throw const Unsupported(.setLocation);
      case RenameItem():
        throw const Unsupported(.rename);
      case SetGlobalSpeedLimits():
        throw const Unsupported(.globalSpeedLimits);
      case ControlDownloads():
        throw const Unsupported(.globalStartStop);
      case VerifyItems():
        throw const Unsupported(.verify);
      case SetLabels():
        throw const Unsupported(.labels);
      case SetAlternativeSpeed():
        throw const Unsupported(.alternativeSpeed);
      case ReannounceItems():
        throw const Unsupported(.reannounce);
      case SetFilesWanted() || SetFilesPriority() || RenameTorrentPath():
        throw const Unsupported(.files);
      case AddTrackers() || RemoveTrackers() || ReplaceTracker():
        throw const Unsupported(.trackers);
      case SetTorrentOptions():
        throw const Unsupported(.itemSpeedLimits);
    }
  }

  @override
  Future<AddResult> add(AddRequest request) async {
    switch (request) {
      case AddLinks():
        throw const Unsupported(.addLinks);
      case AddContainer():
        throw const Unsupported(.addContainers);
      case AddMagnet():
        throw const Unsupported(.addMagnet);
      case AddTorrentFile():
        throw const Unsupported(.addTorrentFile);
    }
  }

  @override
  Future<void> close() => _transport.close();

  Future<Object?> _call(String path, [List<Object?> params = const []]) async {
    try {
      return await _transport.call(path, params);
    } on JdError catch (error) {
      throw ServerError('$error');
    }
  }

  Future<List<Map<String, Object?>>> _queryLinks(
    String path,
    Map<String, Object?> query,
  ) async {
    final links = <Map<String, Object?>>[];
    for (var start = 0; ; start += _page) {
      final page = _maps(
        await _call(path, [
          {...query, 'startAt': start, 'maxResults': _page},
        ]),
      );
      links.addAll(page);
      if (page.length < _page) return links;
    }
  }

  bool _hasChanged(Map<String, Object?> package) {
    final uuid = _uuidOf(package);
    return !_links.containsKey(uuid) ||
        package['running'] == true ||
        _seenPackages[uuid] != jsonEncode(package);
  }

  Future<void> _refreshLinks(List<int>? packages, DateTime now) async {
    final links = await _queryLinks('$_downloads/queryLinks', {
      ...linkFields,
      'packageUUIDs': ?packages,
    });
    final grouped = groupBy(links, _packageUuidOf);
    if (packages == null) _links.clear();
    for (final package in packages ?? grouped.keys) {
      _links[package] = [
        for (final link in grouped[package] ?? const <Map<String, Object?>>[])
          linkOf(link, serverId: serverId, now: now),
      ];
    }
  }

  void _forgetPackagesBut(Set<int> packages) {
    _links.removeWhere((package, _) => !packages.contains(package));
    _seenPackages.removeWhere((package, _) => !packages.contains(package));
  }

  Future<int?> _freeBytes(DateTime now) async {
    final folder = _downloadFolder;
    final known = _freeSpace;
    if (folder == null) return null;
    if (known != null && now.difference(known.at) < _freeSpaceAge) {
      return known.bytes;
    }
    int? bytes;
    try {
      final storage = _maps(await _call('/system/getStorageInfos', [folder]));
      final free = storage.firstOrNull?['free'];
      bytes = free is int ? free : null;
    } on ServerError {
      bytes = null;
    }
    _freeSpace = (at: now, bytes: bytes);
    return bytes;
  }

  static int _intOf(ItemId id) => int.parse(id.nativeId);

  static int _uuidOf(Map<String, Object?> json) => json['uuid']! as int;

  static int _packageUuidOf(Map<String, Object?> json) =>
      json['packageUUID']! as int;

  static List<Map<String, Object?>> _maps(Object? value) => [
    if (value is List)
      for (final element in value)
        if (element is Map<String, Object?>) element,
  ];
}
