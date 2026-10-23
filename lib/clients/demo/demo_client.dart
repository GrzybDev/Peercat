import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/torrent_file/torrent_metainfo.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/domain/server_settings.dart';

/// An invented server that runs inside Peercat, so the app can be tried
/// without a server of one's own.
///
/// Its transfers move on with time and obey commands; nothing leaves the
/// device.
final class DemoClient
    implements
        DownloadClient,
        CaptchaSource,
        LinkCheckSource,
        SettingsSource,
        PortTestSource,
        AccountHostsSource,
        FreeSpaceSource,
        MagnetLinkSource {
  /// Creates the server.
  ///
  /// [serverId] the id of the server profile.
  /// [server] which invented server it is.
  /// [clock] tells the time; tests replace it.
  new({
    required this.serverId,
    required this.server,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// The id of the server profile.
  final String serverId;

  /// Which invented server it is.
  final DemoServer server;

  final DateTime Function() _clock;
  final _torrents = <String, _Torrent>{};
  final _packages = <String, _Package>{};
  final _checks = <String, ({DateTime started, List<_Package> packages})>{};
  final _attention = <AttentionItem>[];
  DateTime? _lastPoll;
  var _paused = false;
  late var _daemon = DaemonOptions(
    downloadDir: '/mnt/data/downloads',
    incompleteDirEnabled: server == .nas,
    incompleteDir: '/mnt/data/downloads/.incomplete',
    renamePartialFiles: true,
    startAddedTorrents: true,
    trashOriginalTorrentFiles: false,
    cacheSizeMegabytes: 4,
    downloadLimited: false,
    downloadLimit: 10 * _megabyte,
    uploadLimited: server == .nas,
    uploadLimit: 5 * _megabyte,
    slowMode: false,
    slowDownloadLimit: 2 * _megabyte,
    slowUploadLimit: 1500000,
    slowSchedule: server == .nas,
    slowFrom: const Duration(hours: 1),
    slowUntil: const Duration(hours: 7),
    slowDays: const {1, 2, 3, 4, 5},
    downloadQueueEnabled: true,
    downloadQueueSize: 3,
    seedQueueEnabled: true,
    seedQueueSize: 5,
    stalledQueueEnabled: true,
    stalledAfter: const Duration(minutes: 30),
    ratioLimited: true,
    ratioLimit: 2,
    idleLimited: true,
    idleLimit: const Duration(minutes: 30),
    peerPort: 51413,
    randomPortOnStart: false,
    portForwarding: true,
    encryption: .preferred,
    peerExchange: true,
    dht: true,
    localPeerDiscovery: true,
    utp: true,
    peerLimit: 240,
    peerLimitPerTorrent: 60,
    blocklistEnabled: server == .nas,
    blocklistUrl: 'https://lists.example.org/level1.gz',
    doneScriptEnabled: server == .nas,
    doneScript: '/opt/scripts/notify.sh',
    addedScriptEnabled: false,
    addedScript: '',
    seedingDoneScriptEnabled: false,
    seedingDoneScript: '',
    defaultTrackers:
        'udp://tracker.example.org:6969/announce\n'
        'https://tracker.example.net/announce',
  );
  var _jdownloader = const JDownloaderOptions(
    simultaneousDownloads: 3,
    perHostDownloads: 1,
    speedLimited: false,
    speedLimit: 10 * _megabyte,
    useAccounts: true,
    autoReconnect: true,
    clipboardMonitoring: true,
    startAfterMove: true,
    autoConfirm: false,
  );
  final _accounts = <PremiumAccount>[
    PremiumAccount(
      id: '1',
      host: 'cloud.example.net',
      username: 'whiskers',
      enabled: true,
      validUntil: DateTime.utc(2026, 12, 31),
      trafficLeft: 588 * _gigabyte,
      trafficMax: 1000 * _gigabyte,
    ),
    PremiumAccount(
      id: '2',
      host: 'files.example.org',
      username: 'whiskers',
      enabled: true,
      problem: .expired,
      validUntil: DateTime.utc(2026, 10, 2),
    ),
    const PremiumAccount(
      id: '3',
      host: 'audiohost.example',
      username: 'whiskers@example.org',
      enabled: true,
    ),
  ];
  var _nextId = 1000;

  static const _gigabyte = 1000000000;
  static const _megabyte = 1000000;

  bool get _isTorrents => server != .computer;

  @override
  Future<ServerInfo> connect() async {
    final now = _clock();
    _lastPoll = now;
    if (_torrents.isEmpty && _packages.isEmpty) _fill(now);
    return ServerInfo(
      kind: _isTorrents ? .transmission : .jdownloader,
      version: switch (server) {
        .nas => '4.1.3',
        .seedbox => '4.0.6',
        .computer => '50120',
      },
      capabilities: _isTorrents
          ? const {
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
              .freeSpace,
              .addMagnet,
              .addTorrentFile,
              .globalStartStop,
              .serverSettings,
            }
          : const {
              .startStop,
              .forceStart,
              .remove,
              .removeWithData,
              .queueMove,
              .setLocation,
              .rename,
              .globalSpeedLimits,
              .freeSpace,
              .addLinks,
              .addContainers,
              .linkGrabber,
              .links,
              .captchas,
              .dialogs,
              .extraction,
              .globalStartStop,
              .serverSettings,
              .accounts,
            },
      route: switch (server) {
        .nas => 'http://192.168.1.20:9091/transmission/rpc',
        .seedbox => 'https://seedbox.example.net/transmission/rpc',
        .computer => 'http://192.168.1.35:3129',
      },
    );
  }

  @override
  Future<Snapshot> poll({PollScope scope = .front}) async {
    final now = _clock();
    final seconds =
        min(now.difference(_lastPoll ?? now).inMilliseconds, 60000) / 1000;
    _lastPoll = now;
    for (final torrent in _torrents.values) {
      torrent.advance(now, seconds, paused: _paused);
    }
    for (final package in _packages.values) {
      package.advance(now, seconds, paused: _paused);
    }
    final items = [
      for (final torrent in _torrents.values) torrent.item(serverId, now),
      for (final package in _packages.values) package.item(serverId, now),
    ];
    return Snapshot(
      items: items,
      stats: ServerStats(
        downloadRate: items.fold(0, (sum, item) => sum + item.downloadRate),
        uploadRate: items.fold(0, (sum, item) => sum + item.uploadRate),
        downloadLimit: _slow ? _daemon.slowDownloadLimit : _downloadLimit,
        uploadLimit: _slow ? _daemon.slowUploadLimit : _uploadLimit,
        normalDownloadLimit: _downloadLimit,
        normalUploadLimit: _uploadLimit,
        alternativeSpeed: _isTorrents ? _slow : null,
        freeBytes: _free,
        downloadsState: _isTorrents ? null : (_paused ? .paused : .running),
        sessionTotals: _isTorrents
            ? const TransferTotals(
                downloadedBytes: 48200 * _megabyte,
                uploadedBytes: 9700 * _megabyte,
                filesAdded: 14,
                active: Duration(days: 2, hours: 4),
                starts: 1,
              )
            : null,
        allTimeTotals: _isTorrents
            ? const TransferTotals(
                downloadedBytes: 3410 * _gigabyte,
                uploadedBytes: 8020 * _gigabyte,
                filesAdded: 1862,
                active: Duration(days: 214),
                starts: 37,
              )
            : null,
      ),
      attention: [
        for (final item in _attention)
          if (item is CaptchaRequest)
            CaptchaRequest(
              id: item.id,
              kind: item.kind,
              host: item.host,
              // The invented captcha never runs out while someone looks.
              expiresAt: now.add(Duration(seconds: 108 - now.second % 30)),
              rawType: item.rawType,
              item: item.item,
            )
          else
            item,
      ],
    );
  }

  @override
  Future<ItemDetails> details(ItemId id, {DetailsScope scope = .all}) async {
    final now = _clock();
    if (_torrents[id.nativeId] case final torrent?) {
      return torrent.details(serverId, now);
    }
    if (_packages[id.nativeId] case final package?) {
      return PackageDetails(
        item: package.item(serverId, now, withUrls: true),
        archives: package.archives,
      );
    }
    throw ServerError('No item ${id.nativeId}');
  }

  @override
  Future<Map<ItemId, String>> magnetLinks(List<ItemId> ids) async => {
    for (final id in ids)
      if (_torrents[id.nativeId] case final torrent?) id: torrent.magnetLink,
  };

  @override
  Future<void> execute(ClientCommand command) async {
    switch (command) {
      case StartItems(:final ids, :final force):
        for (final item in _items(ids)) {
          if (item case _Package(collected: true)) {
            _moveToDownloads(item);
          } else {
            item.start(force: force);
          }
        }
      case StopItems(:final ids):
        for (final item in _items(ids)) {
          item.stop();
        }
      case RemoveItems(:final ids):
        for (final id in ids) {
          _torrents.remove(id.nativeId);
          _packages.remove(id.nativeId);
        }
      case VerifyItems(:final ids):
        _onlyTorrents(Capability.verify);
        for (final id in ids) {
          _torrents[id.nativeId]?.verify();
        }
      case ReannounceItems():
        _onlyTorrents(Capability.reannounce);
      case MoveInQueue(:final ids, :final move):
        _move(ids, move);
      case SetLabels(:final ids, :final labels):
        _onlyTorrents(Capability.labels);
        for (final id in ids) {
          _torrents[id.nativeId]?.labels = {...labels};
        }
      case SetLocation(:final ids, :final path):
        for (final item in _items(ids)) {
          item.folder = path;
        }
      case RenameItem(:final id, :final name):
        for (final item in _items([id])) {
          item.name = name;
        }
      case SetFilesWanted(:final id, :final files, :final wanted):
        final torrent = _torrent(id);
        for (final file in files) {
          if (wanted) {
            torrent.unwanted.remove(file);
          } else {
            torrent.unwanted.add(file);
          }
        }
      case SetFilesPriority(:final id, :final files, :final priority):
        final torrent = _torrent(id);
        for (final file in files) {
          torrent.filePriorities[file] = priority;
        }
      case SetTorrentOptions(:final ids):
        _onlyTorrents(Capability.itemSpeedLimits);
        for (final id in ids) {
          _torrent(id).applyOptions(command);
        }
      case SetGlobalSpeedLimits(
        :final downloadBytesPerSecond,
        :final uploadBytesPerSecond,
      ):
        if (_isTorrents) {
          _daemon = _daemon.merge(
            DaemonOptions(
              downloadLimited: downloadBytesPerSecond != null,
              downloadLimit: downloadBytesPerSecond,
              uploadLimited: uploadBytesPerSecond != null,
              uploadLimit: uploadBytesPerSecond,
            ),
          );
        } else {
          _jdownloader = _jdownloader.merge(
            JDownloaderOptions(
              speedLimited: downloadBytesPerSecond != null,
              speedLimit: downloadBytesPerSecond,
            ),
          );
        }
      case SetAlternativeSpeed(:final enabled):
        _onlyTorrents(Capability.alternativeSpeed);
        _daemon = _daemon.merge(DaemonOptions(slowMode: enabled));
      case SetDaemonOptions(:final options):
        _onlyTorrents(Capability.serverSettings);
        _daemon = _daemon.merge(options);
      case UpdateBlocklist():
        _onlyTorrents(Capability.serverSettings);
      case SetJDownloaderOptions(:final options):
        _onlyPackages(Capability.serverSettings);
        _jdownloader = _jdownloader.merge(options);
      case AddPremiumAccount(:final host, :final username):
        _onlyPackages(Capability.accounts);
        _accounts.add(
          PremiumAccount(
            id: '${_nextId++}',
            host: host,
            username: username,
            enabled: true,
          ),
        );
      case SetAccountsEnabled(:final ids, :final enabled):
        _editAccounts(ids, (account) => _account(account, enabled: enabled));
      case RefreshAccounts(:final ids):
        _editAccounts(ids, (account) => account);
      case RemoveAccounts(:final ids):
        _onlyPackages(Capability.accounts);
        _accounts.removeWhere((account) => ids.contains(account.id));
      case ChangeAccountLogin(:final id, :final username):
        // A new login makes the file host check the account afresh.
        _editAccounts([id], (account) => _account(account, username: username));
      case ReconnectNow():
        _onlyPackages(Capability.serverSettings);
      case ControlDownloads(:final control):
        _paused = control != .start;
        if (_isTorrents) {
          for (final torrent in _torrents.values) {
            control == .start ? torrent.start() : torrent.stop();
          }
        }
      case SolveCaptcha(:final id) || SkipCaptcha(:final id):
        _answer(id);
      case AnswerDialog(:final id):
        _answer(id);
      case ResetLinks(:final links) || ForceLinks(:final links):
        for (final link in _links(links)) {
          link
            ..state = .downloading
            ..error = null;
        }
      case SetLinksEnabled(:final links, :final enabled):
        for (final link in _links(links)) {
          link.enabled = enabled;
        }
      case SetLinksPriority(:final links, :final priority):
        for (final link in _links(links)) {
          link.priority = priority;
        }
      case SetPackagesPriority(:final ids, :final priority):
        _onlyPackages(Capability.links);
        for (final id in ids) {
          if (_packages[id.nativeId] case final package?) {
            package.priority = priority;
            for (final link in package.links) {
              link.priority = priority;
            }
          }
        }
      case RenameTorrentPath() ||
          AddTrackers() ||
          RemoveTrackers() ||
          ReplaceTracker():
        _onlyTorrents(Capability.trackers);
    }
  }

  @override
  Future<AddResult> add(AddRequest request) async {
    final now = _clock();
    final id = '${_nextId++}';
    switch (request) {
      case AddMagnet(:final magnet):
        _onlyTorrents(Capability.addMagnet);
        final hash = (magnet.queryParametersAll['xt'] ?? const [])
            .map((xt) => xt.split(':').last.toLowerCase())
            .firstWhere((_) => true, orElse: () => id.padLeft(40, '0'));
        if (_torrents.containsKey(hash)) {
          return AddResult(id: ItemId(serverId, hash), duplicate: true);
        }
        _torrents[hash] = _Torrent(
          hash: hash,
          name: magnet.queryParameters['dn'] ?? hash,
          files: const [('', 2 * _gigabyte)],
          added: now,
          status: request.startPaused ? .stopped : .downloading,
          downRate: 6 * _megabyte,
          folder: request.destination ?? '/mnt/data/downloads',
          labels: {...request.labels},
        );
        return AddResult(id: ItemId(serverId, hash));
      case AddTorrentFile(:final metainfo):
        _onlyTorrents(Capability.addTorrentFile);
        final torrent = TorrentMetainfo.parse(metainfo);
        if (_torrents.containsKey(torrent.infoHash)) {
          return AddResult(
            id: ItemId(serverId, torrent.infoHash),
            duplicate: true,
          );
        }
        _torrents[torrent.infoHash] = _Torrent(
          hash: torrent.infoHash,
          name: torrent.name,
          files: [
            for (final file in torrent.files) (file.path, file.sizeBytes),
          ],
          added: now,
          status: request.startPaused ? .stopped : .downloading,
          downRate: 8 * _megabyte,
          folder: request.destination ?? '/mnt/data/downloads',
          labels: {...request.labels},
          unwanted: {...request.unwantedFiles},
        );
        return AddResult(id: ItemId(serverId, torrent.infoHash));
      case AddLinks(:final checked?):
        final check = _checks.remove(checked.check);
        for (final package in [...?check?.packages]) {
          final links = [
            for (final link in package.links)
              if (!checked.skipped.contains(ItemId(serverId, link.uuid)))
                _Link(
                  uuid: link.uuid,
                  name: link.name,
                  host: link.host,
                  url: link.url,
                  size: link.size,
                  availability: link.availability,
                  state: link.availability == .offline ? .error : .downloading,
                  rate: 3 * _megabyte,
                ),
          ];
          if (links.isEmpty) continue;
          _packages[package.uuid] = _Package(
            uuid: package.uuid,
            name:
                checked.packageNames[ItemId(serverId, package.uuid)] ??
                package.name,
            folder: request.destination ?? package.folder,
            added: now,
            links: links,
            collected: request.startPaused,
          );
        }
        return const AddResult();
      case AddLinks(:final links, :final packageName):
        if (_isTorrents) throw const Unsupported(.addLinks);
        _packages[id] = _Package(
          uuid: id,
          name: packageName ?? links.first.host,
          folder: request.destination ?? r'D:\Downloads',
          added: now,
          links: [
            for (final (index, link) in links.indexed)
              _Link(
                uuid: '$id$index',
                name: link.pathSegments.lastOrNull ?? link.host,
                host: link.host,
                url: '$link',
                size: 400 * _megabyte,
                state: .downloading,
                rate: 3 * _megabyte,
              ),
          ],
          collected: request.startPaused,
        );
        return const AddResult();
      case AddContainer():
        if (_isTorrents) throw const Unsupported(.addContainers);
        return const AddResult();
    }
  }

  @override
  Future<Uint8List> captchaImage(ItemId id) async => _captcha;

  @override
  Future<void> keepCaptchaAlive(ItemId id) async {}

  @override
  Future<void> close() async {}

  void _onlyTorrents(Capability capability) {
    if (!_isTorrents) throw Unsupported(capability);
  }

  void _onlyPackages(Capability capability) {
    if (_isTorrents) throw Unsupported(capability);
  }

  bool get _slow => _daemon.slowMode ?? false;

  int? get _downloadLimit => _isTorrents
      ? (_daemon.downloadLimited ?? false ? _daemon.downloadLimit : null)
      : (_jdownloader.speedLimited ?? false ? _jdownloader.speedLimit : null);

  int? get _uploadLimit => _isTorrents && (_daemon.uploadLimited ?? false)
      ? _daemon.uploadLimit
      : null;

  void _editAccounts(
    List<String> ids,
    PremiumAccount Function(PremiumAccount account) edit,
  ) {
    _onlyPackages(Capability.accounts);
    for (final (index, account) in _accounts.indexed.toList()) {
      if (ids.contains(account.id)) _accounts[index] = edit(account);
    }
  }

  static PremiumAccount _account(
    PremiumAccount account, {
    bool? enabled,
    String? username,
  }) => PremiumAccount(
    id: account.id,
    host: account.host,
    username: username ?? account.username,
    enabled: enabled ?? account.enabled,
    problem: username == null ? account.problem : null,
    problemText: username == null ? account.problemText : null,
    validUntil: username == null ? account.validUntil : null,
    trafficLeft: account.trafficLeft,
    trafficMax: account.trafficMax,
  );

  @override
  Future<ServerSettings> settings() async => _isTorrents
      ? DaemonSettings(
          options: _daemon,
          version: server == .nas ? '4.1.3' : '4.0.6',
          rpcVersion: server == .nas ? '6.0.1' : '5.3.0',
          jsonRpc: server == .nas,
          blocklistSize: server == .nas ? 412803 : 0,
          configDir: '/var/lib/transmission/.config/transmission-daemon',
        )
      : JDownloaderSettings(options: _jdownloader, accounts: [..._accounts]);

  @override
  Future<String> checkLinks(List<Uri> links) async {
    if (_isTorrents) throw const Unsupported(.addLinks);
    final id = '${_nextId++}';
    final now = _clock();
    final byName = <String, List<_Link>>{};
    for (final (index, link) in links.indexed) {
      final name =
          link.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? link.host;
      final gone = RegExp(
        'extras|deleted|removed',
        caseSensitive: false,
      ).hasMatch(name);
      final stem = name.replaceFirst(
        RegExp(r'(\.part\d+)?\.\w{2,4}$', caseSensitive: false),
        '',
      );
      (byName[stem] ??= []).add(
        _Link(
          uuid: 'check$id-$index',
          name: name,
          host: link.host,
          url: '$link',
          size: gone ? 0 : (1000 + name.hashCode % 900) * _megabyte,
          state: .stopped,
          availability: gone
              ? .offline
              : link.host.startsWith('drive.')
              ? .unknown
              : .online,
        ),
      );
    }
    _checks[id] = (
      started: now,
      packages: [
        for (final (index, MapEntry(key: name, value: links))
            in byName.entries.indexed)
          _Package(
            uuid: 'check$id-p$index',
            name: name,
            folder: r'D:\Downloads',
            added: now,
            links: links,
          ),
      ],
    );
    return id;
  }

  @override
  Future<LinkGrabberSnapshot> checked(String check) async {
    final now = _clock();
    final found = _checks[check];
    final collecting =
        found != null &&
        now.difference(found.started) < const Duration(milliseconds: 1200);
    return LinkGrabberSnapshot(
      packages: [
        for (final package in [...?found?.packages])
          LinkGrabberPackage(
            id: ItemId(serverId, package.uuid),
            name: package.name,
            links: [
              for (final link in package.links)
                link.link(serverId, now, withUrl: true, checking: collecting),
            ],
            sizeBytes: package.links.fold(0, (sum, link) => sum! + link.size),
            savePath: package.folder,
            hosts: {for (final link in package.links) link.host}.toList(),
          ),
      ],
      collecting: collecting,
    );
  }

  @override
  Future<void> dropCheck(String check) async => _checks.remove(check);

  // Every folder of an invented server sits on its one disk.
  @override
  Future<int?> freeSpaceAt(String path) async => _free;

  int get _free => switch (server) {
    .nas => 1200 * _gigabyte,
    .seedbox => 418 * _gigabyte,
    .computer => 286 * _gigabyte,
  };

  @override
  Future<PortCheck> testPort({required bool ipv6}) async {
    _onlyTorrents(Capability.serverSettings);
    return switch ((server, ipv6)) {
      (_, false) => .open,
      (.nas, true) => .closed,
      _ => .unknown,
    };
  }

  @override
  Future<List<String>> accountHosts() async {
    _onlyPackages(Capability.accounts);
    return const [
      'audiohost.example',
      'cloud.example.net',
      'files.example.org',
      'storage.example.com',
      'videohost.example',
    ];
  }

  _Torrent _torrent(ItemId id) =>
      _torrents[id.nativeId] ??
      (throw ServerError('No torrent ${id.nativeId}'));

  List<_Transfer> _items(List<ItemId> ids) => [
    for (final id in ids) ?(_torrents[id.nativeId] ?? _packages[id.nativeId]),
  ];

  Iterable<_Link> _links(List<ItemId> ids) => [
    for (final package in _packages.values)
      for (final link in package.links)
        if (ids.any((id) => id.nativeId == link.uuid)) link,
  ];

  // As JDownloader does, the links that may download move to a new package
  // at the end of the download list, and unavailable ones stay behind.
  void _moveToDownloads(_Package collected) {
    final moving = [
      for (final link in collected.links)
        if (link.availability != .offline) link,
    ];
    if (moving.isEmpty) return;
    collected.links.removeWhere(moving.contains);
    if (collected.links.isEmpty) _packages.remove(collected.uuid);
    final uuid = '${_nextId++}';
    _packages[uuid] = _Package(
      uuid: uuid,
      name: collected.name,
      folder: collected.folder,
      added: collected.added,
      comment: collected.comment,
      links: [for (final link in moving) link..state = .queued],
    )..priority = collected.priority;
  }

  void _move(List<ItemId> ids, QueueMove move) {
    final order = _torrents.values.toList()
      ..sort((a, b) => a.queue.compareTo(b.queue));
    final chosen = order.where((t) => ids.any((id) => id.nativeId == t.hash));
    final rest = order.where((t) => !chosen.contains(t)).toList();
    final position = switch (move) {
      .top => 0,
      .bottom => rest.length,
      .up => max(0, rest.indexWhere((t) => t.queue >= chosen.first.queue) - 1),
      .down => min(rest.length, chosen.last.queue),
    };
    rest.insertAll(position.clamp(0, rest.length), chosen.toList());
    for (final (index, torrent) in rest.indexed) {
      torrent.queue = index;
    }
  }

  void _answer(ItemId id) {
    _attention.removeWhere(
      (item) => switch (item) {
        CaptchaRequest(id: final captcha) => captcha == id,
        ServerDialog(id: final dialog) => dialog == id,
      },
    );
    for (final package in _packages.values) {
      for (final link in package.links) {
        if (link.state == .waitingForUser) link.state = .downloading;
      }
      if (package.extraction == .running) package.extractionPaused = false;
    }
  }

  void _fill(DateTime now) {
    DateTime ago(Duration duration) => now.subtract(duration);
    switch (server) {
      case .nas:
        for (final torrent in [
          _Torrent(
            hash: '5c0f2e4a9d1b7f3368e2a4c90b1d6e7f8a2c4e61',
            name: 'whiskeros-26.04-desktop-amd64.iso',
            files: const [
              ('whiskeros-26.04-desktop-amd64.iso', 5900 * _megabyte),
            ],
            done: 0.61,
            added: ago(const Duration(hours: 9)),
            status: .downloading,
            downRate: 11400000,
            upRate: 800000,
            labels: {'linux'},
            tracker: 'torrents.example.org',
            seeders: 412,
            leechers: 58,
            sending: 37,
            getting: 12,
            comment: 'Whisker OS release images',
          ),
          _Torrent(
            hash: '9a7e1c33b0d24f5e8c6a1b2d3e4f50617a8b9c0d',
            name: 'purrix-13.2.0-amd64-dvd.iso',
            files: const [('purrix-13.2.0-amd64-dvd.iso', 3700 * _megabyte)],
            done: 1,
            added: ago(const Duration(days: 3)),
            finished: ago(const Duration(days: 2, hours: 20)),
            status: .seeding,
            upRate: 1900000,
            uploaded: 8900 * _megabyte,
            labels: {'linux'},
            tracker: 'bt.example.net',
            seeders: 310,
            leechers: 40,
            getting: 14,
          ),
          _Torrent(
            hash: 'b4d2c6a8e0f1a3b5c7d9e1f3a5b7c9d1e3f5a7b9',
            name: 'Moonlit Alley - open film',
            files: const [
              ('Moonlit Alley/moonlit_alley_2160p.mkv', 3900 * _megabyte),
              ('Moonlit Alley/moonlit_alley_en.srt', 80000),
              ('Moonlit Alley/poster.jpg', 1200000),
            ],
            done: 1,
            added: ago(const Duration(days: 1, hours: 4)),
            status: .verifying,
            recheck: 0.34,
            problem: .trackerWarning,
            error: 'udp://tracker.example.org: Connection timed out',
            tracker: 'films.example.org',
            labels: {'films'},
          ),
          _Torrent(
            hash: 'c1e3a5f7b9d0c2e4a6f8b0d2c4e6a8f0b2d4c6e8',
            name: 'Paperclaw Office 26.8 - full set',
            files: const [
              ('PaperclawOffice_26.8_Win_x86-64.msi', 3100 * _megabyte),
              ('PaperclawOffice_26.8_helppack_en.msi', 900 * _megabyte),
            ],
            done: 0.72,
            added: ago(const Duration(hours: 30)),
            status: .stopped,
            problem: .localError,
            error: 'No space left on device',
            folder: '/media/usb/software',
            tracker: 'downloads.example.com',
          ),
          _Torrent(
            hash: 'd7f9b1a3c5e7d9f1b3a5c7e9d1f3b5a7c9e1d3f5',
            name: 'Kittenix-Workstation-Live-43-1.6.x86_64.iso',
            files: const [
              ('Kittenix-Workstation-Live-43-1.6.x86_64.iso', 2400 * _megabyte),
            ],
            done: 0.18,
            added: ago(const Duration(hours: 50)),
            status: .stopped,
            labels: {'linux'},
            tracker: 'mirror.example.net',
          ),
          _Torrent(
            hash: 'e2a4c6e8a0c2e4a6c8e0a2c4e6a8c0e2a4c6e8a0',
            name: 'Furball-16.0-DVD-x86_64.iso',
            files: const [('Furball-16.0-DVD-x86_64.iso', 4300 * _megabyte)],
            done: 1,
            added: ago(const Duration(hours: 14)),
            finished: _today(now, 1, 12),
            status: .stopped,
            isFinished: true,
            uploaded: 4300 * _megabyte,
            tracker: 'seed.example.org',
          ),
        ]) {
          _torrents[torrent.hash] = torrent;
        }
      case .seedbox:
        for (final torrent in [
          _Torrent(
            hash: 'f3b5d7f9b1d3f5b7d9f1b3d5f7b9d1f3b5d7f9b1',
            name: 'clawos-2026.10.01-x86_64.iso',
            files: const [('clawos-2026.10.01-x86_64.iso', 1400 * _megabyte)],
            done: 1,
            added: ago(const Duration(days: 6)),
            finished: ago(const Duration(days: 6)),
            status: .seeding,
            upRate: 600000,
            uploaded: 1290 * _megabyte,
            labels: {'linux'},
            tracker: 'clawos.example.org',
            getting: 9,
          ),
          _Torrent(
            hash: 'a6c8e0a2c4e6a8c0e2a4c6e8a0c2e4a6c8e0a2c4',
            name: 'Sunny Meadow 4K 60 fps',
            files: const [
              ('Sunny Meadow/sunny_meadow_2160p_60fps.mp4', 8800 * _megabyte),
            ],
            done: 1,
            added: ago(const Duration(days: 9)),
            finished: ago(const Duration(days: 8)),
            status: .seeding,
            upRate: 800000,
            uploaded: 44880 * _megabyte,
            labels: {'films'},
            tracker: 'films.example.org',
            getting: 4,
          ),
          _Torrent(
            hash: 'b7d9f1b3d5f7b9d1f3b5d7f9b1d3f5b7d9f1b3d5',
            name: 'Ember Tail (2010) 4K',
            files: const [
              (
                'Ember Tail (2010) 4K/Ember.Tail.2010.4K.HDR.mkv',
                10600 * _megabyte,
              ),
              ('Ember Tail (2010) 4K/Subtitles/ember_tail_pl.srt', 86000),
              ('Ember Tail (2010) 4K/Subtitles/ember_tail_en.srt', 82000),
              ('Ember Tail (2010) 4K/Subtitles/ember_tail_de.srt', 84000),
              ('Ember Tail (2010) 4K/Subtitles/ember_tail_fr.srt', 80000),
              ('Ember Tail (2010) 4K/Extras/making-of.mkv', 590 * _megabyte),
            ],
            done: 0.12,
            added: ago(const Duration(hours: 3)),
            status: .queuedToDownload,
            queue: 1,
            labels: {'films'},
            tracker: 'films.example.org',
            unwanted: {3, 4},
          ),
          _Torrent(
            hash: 'c8e0a2c4e6a8c0e2a4c6e8a0c2e4a6c8e0a2c4e6',
            name: 'Starlit Laundry (2015) 4K',
            files: const [('Starlit Laundry (2015) 4K.mkv', 6800 * _megabyte)],
            done: 1,
            added: ago(const Duration(hours: 20)),
            finished: _today(now, 6, 30),
            status: .queuedToSeed,
            labels: {'films'},
            tracker: 'films.example.org',
          ),
        ]) {
          _torrents[torrent.hash] = torrent;
        }
      case .computer:
        _packages['5001'] = _Package(
          uuid: '5001',
          name: 'Copperwing (2025) 4K',
          folder: r'D:\Downloads\Copperwing (2025) 4K',
          added: ago(const Duration(hours: 2)),
          comment: '4K release, subtitles included',
          links: [
            _Link(
              uuid: '6001',
              name: 'Copperwing.2025.4K.part1.rar',
              host: 'cloud.example.net',
              size: 2000 * _megabyte,
              done: 1,
              state: .finished,
            ),
            _Link(
              uuid: '6002',
              name: 'Copperwing.2025.4K.part2.rar',
              host: 'cloud.example.net',
              size: 2000 * _megabyte,
              done: 0.36,
              state: .downloading,
              rate: 7800000,
            ),
            _Link(
              uuid: '6003',
              name: 'Copperwing.2025.4K.part3.rar',
              host: 'cloud.example.net',
              size: 2200 * _megabyte,
              state: .queued,
            ),
          ],
          archiveName: 'Copperwing.2025.4K.part1.rar',
        );
        _packages['5002'] = _Package(
          uuid: '5002',
          name: 'Podcasts - October',
          folder: r'D:\Downloads\Podcasts',
          added: ago(const Duration(minutes: 40)),
          links: [
            for (var episode = 1; episode <= 6; episode++)
              _Link(
                uuid: '610$episode',
                name: 'episode-$episode.mp3',
                host: 'audiohost.example',
                size: 64 * _megabyte,
                state: episode == 1 ? .waitingForUser : .queued,
              ),
          ],
        );
        _packages['5003'] = _Package(
          uuid: '5003',
          name: 'GPU drivers 26.10',
          folder: r'D:\Downloads\GPU drivers 26.10',
          added: ago(const Duration(hours: 5)),
          finished: _today(now, 8, 55),
          links: [
            for (var part = 1; part <= 3; part++)
              _Link(
                uuid: '620$part',
                name: 'gpu-drivers-26.10.part$part.rar',
                host: 'files.example.org',
                size: 600 * _megabyte,
                done: 1,
                state: .finished,
              ),
          ],
          extraction: .running,
          extractionProgress: 0.43,
          extractionPaused: true,
          archiveName: 'gpu-drivers-26.10.part1.rar',
        );
        _packages['5004'] = _Package(
          uuid: '5004',
          name: 'Lunar mission archive (14 files)',
          folder: r'D:\Downloads\Lunar archive',
          added: ago(const Duration(hours: 1)),
          links: [
            for (final (index, name) in const [
              'mission_audio_part01.mp3',
              'flight_plan.pdf',
              'surface_16mm.mp4',
              'magazine_40_photos.zip',
              'press_kit.pdf',
            ].indexed)
              _Link(
                uuid: '630$index',
                name: name,
                host: 'archive.example.org',
                size: [286, 48, 3400, 1100, 22][index] * _megabyte,
                done: index < 2 ? 1 : 0,
                state: switch (index) {
                  0 || 1 => .finished,
                  2 => .waitingForHost,
                  _ => .queued,
                },
                waitUntil: index == 2
                    ? now.add(const Duration(minutes: 2, seconds: 14))
                    : null,
              ),
          ],
        );
        _packages['5005'] = _Package(
          uuid: '5005',
          name: 'Offline documentation',
          folder: r'D:\Downloads\Documentation',
          added: ago(const Duration(days: 1)),
          links: [
            _Link(
              uuid: '6401',
              name: 'api_reference.zip',
              host: 'docs.example.org',
              size: 12 * _megabyte,
              state: .error,
              error: 'File not found',
              availability: .offline,
              url: 'https://docs.example.org/f/8k2/api_reference.zip',
            ),
            for (var part = 2; part <= 4; part++)
              _Link(
                uuid: '640$part',
                name: 'guide_$part.pdf',
                host: 'docs.example.org',
                size: 4 * _megabyte,
                done: 1,
                state: .finished,
              ),
          ],
        );
        _packages['5006'] = _Package(
          uuid: '5006',
          name: 'Photography course - modules 1-4',
          folder: r'D:\Downloads\Photography course',
          added: ago(const Duration(minutes: 25)),
          collected: true,
          links: [
            for (var module = 1; module <= 4; module++)
              _Link(
                uuid: '650$module',
                name: 'photography-module-$module.zip',
                host: module == 4 ? 'files.example.org' : 'cloud.example.net',
                size: (module == 4 ? 200 : 1000) * _megabyte,
                state: .queued,
                availability: module == 4 ? .offline : .online,
              ),
          ],
        );
        _attention.addAll([
          CaptchaRequest(
            id: ItemId(serverId, '7001'),
            kind: .text,
            host: 'audiohost.example',
            expiresAt: now.add(const Duration(seconds: 108)),
            rawType: 'BasicCaptchaChallenge',
            item: ItemId(serverId, '5002'),
          ),
          ServerDialog(
            id: ItemId(serverId, '7002'),
            type:
                'org.jdownloader.extensions.extraction.gui.'
                'IfFileExistsDialogInterface',
            title: 'File already exists',
            message: r'D:\Downloads\GPU drivers 26.10\driver\setup.exe',
            expiresAt: now.add(const Duration(seconds: 52)),
            canRemember: true,
            fields: const [
              DialogField(
                name: 'action',
                type: 'IfFileExistsAction',
                options: [
                  DialogOption(value: 'OVERWRITE_FILE', label: 'Overwrite'),
                  DialogOption(value: 'SKIP_FILE', label: 'Skip'),
                  DialogOption(value: 'AUTO_RENAME', label: 'Rename'),
                ],
              ),
            ],
          ),
        ]);
    }
  }

  static DateTime _today(DateTime now, int hour, int minute) {
    final local = now.toLocal();
    final moment = DateTime(local.year, local.month, local.day, hour, minute);
    return moment.isAfter(local)
        ? moment.subtract(const Duration(days: 1))
        : moment;
  }
}

/// What both kinds of invented transfers can do.
sealed class _Transfer {
  String get name;
  set name(String name);
  String get folder;
  set folder(String folder);
  void start({bool force = false});
  void stop();
}

final class _Torrent implements _Transfer {
  new({
    required this.hash,
    required this.name,
    required this.files,
    required this.added,
    required this.status,
    this._done = 0,
    this.finished,
    this.downRate = 0,
    this.upRate = 0,
    int uploaded = 0,
    this.labels = const {},
    this.folder = '/mnt/data/downloads/linux',
    this.tracker = 'tracker.example.org',
    this.problem = .none,
    this.error,
    this.recheck = 0,
    this.queue = 0,
    this.seeders = 120,
    this.leechers = 20,
    this.sending = 0,
    this.getting = 0,
    this.isFinished = false,
    this.comment,
    Set<int>? unwanted,
  }) : uploaded = uploaded.toDouble(),
       unwanted = unwanted ?? {};

  final String hash;
  @override
  String name;
  final List<(String, int)> files;
  final DateTime added;
  TorrentStatus status;
  final double _done;
  late double doneBytes = _done * wantedBytes;
  DateTime? finished;
  final int downRate;
  final int upRate;
  double uploaded;
  Set<String> labels;
  @override
  String folder;
  final String tracker;
  TorrentProblem problem;
  String? error;
  double recheck;
  int queue;
  final int seeders;
  final int leechers;
  final int sending;
  final int getting;
  bool isFinished;
  final String? comment;
  final Set<int> unwanted;
  final filePriorities = <int, TorrentPriority>{};
  TorrentPriority priority = .normal;
  bool downloadLimited = false;
  int downloadLimit = 5000000;
  bool uploadLimited = true;
  int uploadLimit = 2000000;
  SeedLimitMode ratioMode = .global;
  SeedLimitMode idleMode = .custom;
  int peerLimit = 50;

  int get totalBytes => files.fold(0, (sum, file) => sum + file.$2);

  int get wantedBytes => [
    for (final (index, file) in files.indexed)
      if (!unwanted.contains(index)) file.$2,
  ].fold(0, (sum, size) => sum + size);

  double _wobble(DateTime now, int phase) =>
      0.82 +
      0.36 * (0.5 + 0.5 * sin(now.millisecondsSinceEpoch / 5300 + phase));

  int downloadRate(DateTime now) => status == .downloading
      ? (downRate * _wobble(now, hash.hashCode)).round()
      : 0;

  int uploadRate(DateTime now) => status == .downloading || status == .seeding
      ? (upRate * _wobble(now, hash.hashCode + 3)).round()
      : 0;

  void advance(DateTime now, double seconds, {required bool paused}) {
    if (paused) return;
    switch (status) {
      case .downloading:
        doneBytes = min(
          doneBytes + downloadRate(now) * seconds,
          wantedBytes * 1.0,
        );
        if (doneBytes >= wantedBytes) {
          status = .seeding;
          finished = now;
        }
      case .verifying:
        recheck += seconds * 0.004;
        if (recheck >= 1) {
          recheck = 0;
          status = .seeding;
        }
      case .stopped ||
          .queuedToVerify ||
          .queuedToDownload ||
          .queuedToSeed ||
          .seeding:
        break;
    }
    uploaded += uploadRate(now) * seconds;
  }

  @override
  void start({bool force = false}) {
    if (problem == .localError) {
      problem = .none;
      error = null;
    }
    status = doneBytes >= wantedBytes ? .seeding : .downloading;
    isFinished = false;
  }

  @override
  void stop() => status = .stopped;

  void verify() {
    status = .verifying;
    recheck = 0;
  }

  void applyOptions(SetTorrentOptions options) {
    downloadLimited = options.downloadLimited ?? downloadLimited;
    downloadLimit = options.downloadLimit ?? downloadLimit;
    uploadLimited = options.uploadLimited ?? uploadLimited;
    uploadLimit = options.uploadLimit ?? uploadLimit;
    ratioMode = options.ratioMode ?? ratioMode;
    idleMode = options.idleMode ?? idleMode;
    peerLimit = options.peerLimit ?? peerLimit;
    priority = options.priority ?? priority;
  }

  DownloadItem item(String serverId, DateTime now) {
    final down = downloadRate(now);
    final left = wantedBytes - doneBytes;
    return DownloadItem(
      id: ItemId(serverId, hash),
      name: name,
      state: switch (status) {
        _ when problem == .localError || problem == .trackerError => .error,
        .stopped => isFinished ? .finished : .stopped,
        .queuedToVerify || .queuedToDownload || .queuedToSeed => .queued,
        .verifying => .verifying,
        .downloading => .downloading,
        .seeding => .seeding,
      },
      rawState: '${status.index} ${status.name}',
      progress: status == .verifying ? recheck : doneBytes / wantedBytes,
      sizeBytes: wantedBytes,
      doneBytes: doneBytes.round(),
      downloadRate: down,
      uploadRate: uploadRate(now),
      eta: down > 0 ? Duration(seconds: (left / down).round()) : null,
      addedAt: added,
      finishedAt: finished,
      savePath: folder,
      errorText: error,
      labels: labels,
      extras: TorrentExtras(
        infoHash: hash,
        serverNumber: hash.hashCode % 90 + 1,
        status: status,
        problem: problem,
        totalBytes: totalBytes,
        downloadedEverBytes: doneBytes.round(),
        uploadedEverBytes: uploaded.round(),
        ratio: doneBytes == 0 ? null : uploaded / max(doneBytes, 1),
        peersConnected: sending + getting,
        peersSendingToUs: status == .downloading ? sending : 0,
        peersGettingFromUs: getting,
        queuePosition: queue,
        priority: priority,
        trackerHost: tracker,
        seedingTime: finished == null
            ? Duration.zero
            : now.difference(finished!),
        lastActiveAt: status == .downloading || status == .seeding
            ? now
            : finished ?? added,
      ),
    );
  }

  TorrentDetails details(String serverId, DateTime now) {
    final share = wantedBytes == 0 ? 0.0 : doneBytes / wantedBytes;
    return TorrentDetails(
      item: item(serverId, now),
      files: [
        for (final (index, (path, size)) in files.indexed)
          TorrentFileEntry(
            index: index,
            path: path,
            sizeBytes: size,
            doneBytes: unwanted.contains(index) ? 0 : (size * share).round(),
            wanted: !unwanted.contains(index),
            priority: filePriorities[index] ?? .normal,
          ),
      ],
      trackers: [
        TorrentTracker(
          id: 0,
          tier: 0,
          announce: 'https://$tracker/announce',
          host: tracker,
          activity: .waiting,
          lastAnnounceSucceeded: true,
          lastAnnounceResult: 'Success',
          lastAnnounceAt: now.subtract(const Duration(minutes: 6)),
          nextAnnounceAt: now.add(const Duration(minutes: 24)),
          seeders: seeders,
          leechers: leechers,
          downloads: 18204,
        ),
        TorrentTracker(
          id: 1,
          tier: 1,
          announce: 'https://ipv6.$tracker/announce',
          host: 'ipv6.$tracker',
          activity: .waiting,
          lastAnnounceSucceeded: true,
          lastAnnounceResult: 'Success',
          lastAnnounceAt: now.subtract(const Duration(minutes: 4)),
          nextAnnounceAt: now.add(const Duration(minutes: 26)),
          seeders: 96,
          leechers: 11,
          downloads: 3410,
        ),
        TorrentTracker(
          id: 2,
          tier: 2,
          announce: 'udp://tracker.example.org:6969/announce',
          host: 'tracker.example.org',
          activity: .waiting,
          isBackup: true,
          lastAnnounceSucceeded: false,
          lastAnnounceResult: 'Connection timed out',
          lastAnnounceAt: now.subtract(const Duration(minutes: 1)),
          nextAnnounceAt: now.add(const Duration(minutes: 4)),
        ),
      ],
      peers: [
        if (status == .downloading || status == .seeding)
          for (final (index, (address, client, progress, down, up)) in const [
            ('198.51.100.23', 'Kittorrent 5.1.2', 1.0, 1900000, 0),
            ('203.0.113.87', 'Transmission 4.0.6', 1.0, 1600000, 0),
            ('2001:db8:4f2::1c', 'Purrlink 2.1.1', 1.0, 1200000, 0),
            ('192.0.2.144', 'Whiskerbit 2.0.11', 1.0, 900000, 0),
            ('198.51.100.201', 'Kittorrent 5.0.4', 0.87, 700000, 200000),
            ('2001:db8:a0::7', 'Tailswarm 0.15.1', 1.0, 300000, 0),
            ('192.0.2.9', 'Pawshare 3.8', 0.12, 0, 200000),
          ].indexed)
            TorrentPeer(
              address: address,
              port: 51413 + index,
              client: client,
              flags: index.isEven ? 'DEX' : 'uEI',
              progress: progress,
              downloadRate: status == .downloading ? down : 0,
              uploadRate: up,
              isEncrypted: true,
              isUtp: index.isOdd,
              isIncoming: index % 3 == 0,
            ),
      ],
      options: TorrentOptions(
        downloadLimited: downloadLimited,
        downloadLimit: downloadLimit,
        uploadLimited: uploadLimited,
        uploadLimit: uploadLimit,
        ratioMode: ratioMode,
        ratioLimit: 2,
        idleMode: idleMode,
        idleLimit: const Duration(minutes: 15),
        peerLimit: peerLimit,
        priority: priority,
        honorsSessionLimits: true,
        queuePosition: queue,
        group: '',
      ),
      corruptBytes: 1200000,
      verifiedBytes: doneBytes.round(),
      availableBytes: wantedBytes - doneBytes.round(),
      pieceCount: (totalBytes / 2097152).ceil(),
      pieceSize: 2097152,
      downloadingTime: const Duration(minutes: 38),
      startedAt: added,
      createdAt: added.subtract(const Duration(days: 180)),
      creator: 'Transmission/4.1.3',
      comment: comment,
      magnetLink: magnetLink,
    );
  }

  String get magnetLink =>
      'magnet:?xt=urn:btih:$hash&dn=${Uri.encodeComponent(name)}';
}

final class _Link {
  new({
    required this.uuid,
    required this.name,
    required this.host,
    required this.size,
    required this.state,
    this.done = 0,
    this.rate = 0,
    this.waitUntil,
    this.error,
    this.availability = .online,
    String? url,
  }) : doneBytes = done * size,
       url = url ?? 'https://$host/f/${uuid.hashCode.toRadixString(36)}/$name';

  final String uuid;
  final String name;
  final String host;
  final String url;
  final int size;
  final double done;
  double doneBytes;
  ItemState state;
  final int rate;
  DateTime? waitUntil;
  String? error;
  LinkAvailability availability;
  bool enabled = true;
  HosterPriority priority = .normal;

  HosterLink link(
    String serverId,
    DateTime now, {
    bool withUrl = false,
    bool checking = false,
    bool collected = false,
  }) {
    final speed = state == .downloading
        ? (rate *
                  (0.8 +
                      0.4 *
                          (0.5 + 0.5 * sin(now.millisecondsSinceEpoch / 4100))))
              .round()
        : 0;
    return HosterLink(
      id: ItemId(serverId, uuid),
      name: name,
      state: !enabled
          ? .stopped
          : collected
          ? .collected
          : state,
      rawState: collected
          ? ''
          : switch (state) {
              .downloading => 'PluginProgress: DOWNLOAD',
              .waitingForHost => 'PluginProgress: WAIT',
              .waitingForUser => 'PluginProgress: CAPTCHA',
              .finished => 'FinalLinkState: FINISHED',
              .error => 'FinalLinkState: OFFLINE',
              _ => '',
            },
      host: host,
      url: withUrl ? url : null,
      sizeBytes: size,
      doneBytes: doneBytes.round(),
      downloadRate: speed,
      eta: speed > 0
          ? Duration(seconds: ((size - doneBytes) / speed).round())
          : null,
      waitUntil: state == .waitingForHost ? waitUntil : null,
      enabled: enabled,
      priority: priority,
      availability: checking ? .unknown : availability,
      errorText: error,
    );
  }
}

final class _Package implements _Transfer {
  new({
    required this.uuid,
    required this.name,
    required this.folder,
    required this.added,
    required this.links,
    this.finished,
    this.comment,
    this.extraction,
    this.extractionProgress = 0,
    this.extractionPaused = false,
    this.archiveName,
    this.collected = false,
  });

  final String uuid;
  @override
  String name;
  @override
  String folder;
  final DateTime added;
  final List<_Link> links;
  DateTime? finished;
  final String? comment;
  ExtractionState? extraction;
  double extractionProgress;
  bool extractionPaused;
  final String? archiveName;

  /// Whether the package waits in the link grabber for a start.
  final bool collected;

  HosterPriority priority = .normal;

  void advance(DateTime now, double seconds, {required bool paused}) {
    if (paused || collected) return;
    for (final link in links) {
      switch (link.state) {
        case .downloading when link.enabled:
          link.doneBytes = min(
            link.doneBytes + link.link('', now).downloadRate * seconds,
            link.size * 1.0,
          );
          if (link.doneBytes >= link.size) link.state = .finished;
        case .waitingForHost when !now.isBefore(link.waitUntil ?? now):
          link.state = .downloading;
        case .downloading ||
            .seeding ||
            .stopped ||
            .queued ||
            .collected ||
            .verifying ||
            .waitingForHost ||
            .waitingForUser ||
            .extracting ||
            .finished ||
            .error:
      }
    }
    if (!links.any((link) => link.state == .downloading)) {
      final next = links.where((link) => link.state == .queued).firstOrNull;
      if (next != null && links.every((l) => l.state != .waitingForUser)) {
        next.state = .downloading;
      }
    }
    if (extraction == .running && !extractionPaused) {
      extractionProgress = min(extractionProgress + seconds * 0.01, 1);
      if (extractionProgress >= 1) extraction = .succeeded;
    }
  }

  @override
  void start({bool force = false}) {
    for (final link in links) {
      link.enabled = true;
      if (link.state == .stopped) link.state = .queued;
    }
  }

  @override
  void stop() {
    for (final link in links) {
      if (link.state == .downloading) link.state = .stopped;
    }
  }

  List<PackageArchive> get archives => [
    if (archiveName case final name?)
      PackageArchive(
        id: '${uuid}a',
        name: name,
        state: extraction ?? .pending,
        parts: {
          for (final link in links)
            link.name: link.state == .finished
                ? .complete
                : link.doneBytes > 0
                ? .incomplete
                : .missing,
        },
      ),
  ];

  DownloadItem item(String serverId, DateTime now, {bool withUrls = false}) {
    final hosterLinks = [
      for (final link in links)
        link.link(serverId, now, withUrl: withUrls, collected: collected),
    ];
    if (collected) {
      int count(LinkAvailability availability) =>
          links.where((link) => link.availability == availability).length;
      return DownloadItem(
        id: ItemId(serverId, uuid),
        name: name,
        state: .collected,
        rawState:
            'LinkGrabber: ONLINE ${count(.online)}, '
            'OFFLINE ${count(.offline)}, UNKNOWN ${count(.unknown)}',
        sizeBytes: links
            .where((link) => link.enabled)
            .fold(0, (sum, link) => sum! + link.size),
        addedAt: added,
        savePath: folder,
        extras: PackageExtras(
          hosts: {for (final link in links) link.host}.toList(),
          links: hosterLinks,
          priority: priority,
          comment: comment,
        ),
      );
    }
    final size = links.fold(0, (sum, link) => sum + link.size);
    final done = links.fold<double>(0, (sum, link) => sum + link.doneBytes);
    final rate = hosterLinks.fold(0, (sum, link) => sum + link.downloadRate);
    final enabled = hosterLinks.where((link) => link.enabled);
    final state = extraction == .running
        ? ItemState.extracting
        : enabled.any((link) => link.state == .waitingForUser)
        ? ItemState.waitingForUser
        : enabled.any((link) => link.state == .downloading)
        ? ItemState.downloading
        : enabled.any((link) => link.state == .waitingForHost)
        ? ItemState.waitingForHost
        : enabled.any((link) => link.state == .error)
        ? ItemState.error
        : enabled.every((link) => link.state == .finished)
        ? ItemState.finished
        : enabled.isEmpty
        ? ItemState.stopped
        : ItemState.queued;
    final deciding = enabled.firstWhere(
      (link) => link.state == state,
      orElse: () => hosterLinks.first,
    );
    return DownloadItem(
      id: ItemId(serverId, uuid),
      name: name,
      state: state,
      rawState: state == .extracting
          ? 'ExtractionStatus: RUNNING'
          : deciding.rawState,
      progress: state == .extracting
          ? extractionProgress
          : size == 0
          ? null
          : done / size,
      sizeBytes: size,
      doneBytes: done.round(),
      downloadRate: rate,
      eta: rate > 0 ? Duration(seconds: ((size - done) / rate).round()) : null,
      addedAt: added,
      finishedAt: state == .finished || state == .extracting ? finished : null,
      savePath: folder,
      errorText: state == .error ? deciding.errorText : null,
      extras: PackageExtras(
        hosts: {for (final link in links) link.host}.toList(),
        links: hosterLinks,
        priority: priority,
        comment: comment,
      ),
    );
  }
}

// An invented captcha with the text k7Rm2x.
final Uint8List _captcha = base64.decode(
  'iVBORw0KGgoAAAANSUhEUgAAAMgAAAA4BAMAAABK5Kq0AAAAGFBMVEXu8OTIy76VgGVsaV'
  'Q3PCkwNiQvNiMvNSPG9wD/AAAE1UlEQVR42u2Wz28ctxXHP+QKiRQ0XnK2QFUHsTkUjCaH'
  'BNpdH3orAqf/Qf7MpP0H4qD3aLVGA/RSL4dWCkRFsUOuUcCTFiJ74MyunFiOU0Q66Z34Zs'
  'j3fT++75FwK7dyKz8lYrfUEK4ZpFJacxKvBWRvWEzuC3VNgexAnuYp46sDVsD/nc4tSHbT'
  '12X1UQQ0Objm54OMdsu7+7nprtp3/s5vD/ZPz9/Rdw9/Pop8s225PQXa1SlMjq8LZJC1B/'
  'uDTNp5/aY1eUNpDFK9RPSjY1FljybHXwrkpRi0auPICNTsma1RrglXg1hIfvfptWoEbCR5'
  'MY5HRuXHD3JUyIlNp6OpXsQfHQfsHtIA0pL7IvVqv3Grfrs9YxzIefXfb6Yg5mopZobN8S'
  'IQzLwBEBNJDnHrI3sW1+cWiPxREe78CbDWgZjp9FXZ2xfXwDMXhdVqPc0bZfOioQLlK+N9'
  'Pbv4C/BAaxh/8eCY9GeTPOxtQ2ssArs6UmoB4KTVwkS9Ln/d3hQiVkGK4tOs0Zz8+xNHKC'
  'kkS/MP6SuA9bgGZ9ZRReMA5Evps8nF9GUDUNVWa6F3nQJZ2iSgJTsBciHHDEmG5GSdyrxt'
  'l2BWUsW0cq/sEzl+HAEezqzWiktWQJh0pshLWC1Ly0REIUNolzAehvqFx0+duL/yr2jG7O'
  'X8aV8wrYr/L7FyM1f5JAJtBJscoCDDu195m+LWpQY0z4faXwZRkM7u+R1Vc8ghXuqwevap'
  'yV8O+a3wuUQSYJMlzxSmd6mNjCZ/WMofgQjIYirMoIXgVp83l9u4eYLpZ34GHARQA/NdVe'
  'P7OzBFmK1bb38AIg0wMaIqKCGvTk4bGqW2BSGv4hnTy1dMBA0ZhEnVDHLofVxi9ZKE2dkG'
  'MBnEJ1AXWNU2EZBh8MIA2Sc7UgPXts5l0Hk0V9EtTnt7F89dVuCKKvuvNnmQDQhvAZvLLV'
  'mlPmSJBxxuVI7loeR9Ln49bRcnqwZfVJEQU+hVWcCKjbQEcQ+DxJcSjkMJWRoPcBFJR70q'
  'BkbajDD3ny5ciNA7Vd8njxhUiZMWWTozXESonbTG9QXXsYRsUjH5V5DHYFIEBQF0wor8ja'
  'n6vk0YsNUiIsygSnCYwQZPoMKRSE9KcSM4aewwfP4FTIxNXhReReSstS0fP5PzRzNd5pGx'
  '3Fl6CkecNFYCTibfN2sLwtg00EGkuP0PsQxxLZMngACtCBO79ni0rqr5Z9OyXa5xMClTTy'
  'YJ2B2RU0QcJd+zApELKaRBF9c9jO4VRlW1mMZ2tW6Xvs+tFgqwaWQ8KbI57k9LsMl5i9Cg'
  'yR6U33JP50I8J2tVOmONvDdx0mjYWNqvH4vWk1wMYZgaNm30WJH714BN3o2wyZO1nnxwgD'
  'hsNh8iDkNHqHSA9y7OC7k3D9U+ou5ifu93Xhy6X/0+vgh/677rbPKQg9NdVPGA9Vmd/Ed6'
  '/yDLuwq5/886eRiVmoZNvd91nUAfCv7z1jmETa217Q508oAcd3Td91poSejEb87yi/PuQG'
  's9MOK7gxddx36Hi3wYNm9v3r/z/T76hYuAMH53l1MqK/pmtsL+/RWXvVDkV9/liHefXPlW'
  'uPJR9uiXeXC/9nFX5RsA4SZA6nADION4/SBS3wCIaG8ARI+5fhDV3gCI8dzKrdwK8D/5Nj'
  'jXav0mywAAAABJRU5ErkJggg==',
);
