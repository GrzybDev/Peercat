import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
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
import 'package:peercat/domain/server_settings.dart';

part 'jdownloader_collector.dart';

/// A JDownloader 2, reached through My.JDownloader or its local API.
///
/// Items are the packages of the download list, followed by those that wait
/// in the link grabber until they are started.
final class JDownloaderClient
    implements
        DownloadClient,
        CaptchaSource,
        LinkCheckSource,
        ChangeSource,
        SettingsSource,
        AccountHostsSource,
        FreeSpaceSource {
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
  /// [appKey] the key Peercat identifies itself with, from
  /// [clientIdentifier].
  /// [onSecretsChanged] receives the secrets of each renewed session, to
  /// store them.
  factory myJDownloader({
    required String serverId,
    required MyJDownloaderConnection connection,
    required MyJDownloaderSecrets secrets,
    required String appKey,
    void Function(MyJDownloaderSecrets secrets)? onSecretsChanged,
  }) => JDownloaderClient(
    serverId,
    MyJDownloaderTransport(
      MyJDownloaderSession(
        secrets,
        appKey: appKey,
        onSecretsChanged: onSecretsChanged,
      ),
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
        idleTimeout: jdIdleTimeout,
        username: connection.username,
        password: password,
        pinnedCertificate: connection.pinnedCertificate,
      ),
    ),
  );

  /// Checks the device's direct connection, for a server reached through
  /// My.JDownloader; null for other connections.
  Future<DirectConnectionReport?> checkDirectConnection() async =>
      switch (_transport) {
        final MyJDownloaderTransport transport => await transport.checkDirect(),
        _ => null,
      };

  static const _downloads = '/downloadsV2';
  static const _grabber = '/linkgrabberv2';
  static const _generalSettings = 'org.jdownloader.settings.GeneralSettings';
  static const _reconnectSettings = 'jd.controlling.reconnect.ReconnectConfig';
  static const _windowSettings =
      'org.jdownloader.settings.GraphicalUserInterfaceSettings';
  static const _grabberSettings =
      'org.jdownloader.gui.views.linkgrabber.addlinksdialog.'
      'LinkgrabberSettings';
  // JDownloader matches the pattern against the whole "interface.key", and
  // takes no backslash in it.
  static const _optionsPattern =
      '.*[.](MaxSimultaneDownloads|MaxSimultaneDownloadsPerHost|'
      'MaxDownloadsPerHostEnabled|DownloadSpeedLimit|DownloadSpeedLimitEnabled|'
      'UseAvailableAccounts|AutoReconnectEnabled|ClipboardMonitored|'
      'LinkgrabberAutoStartEnabled|LinkgrabberAutoConfirmEnabled|'
      'AutoConfirmDelay)';
  static const Map<String, Object?> _accountQuery = {
    'userName': true,
    'validUntil': true,
    'trafficLeft': true,
    'trafficMax': true,
    'enabled': true,
    'valid': true,
    'error': true,
  };
  static const _top = -1;

  // Pages keep a relay answer small enough, as each link with its status
  // takes up to a kilobyte.
  static const _page = 500;
  static const _freeSpaceAge = Duration(minutes: 1);
  static const _crawlCheck = Duration(milliseconds: 500);
  static const _crawlChecks = 20;
  // An add that asks to start waits in the link grabber for JDownloader's
  // own confirmation, about 15 s after its last link.
  static const _startingAdd = Duration(minutes: 2);
  // A checked add waits as long as the review follows a check.
  static const _linkCheckChecks = 60;

  // The package list, its links and the toolbar are read again on a change
  // of the structure or of the running packages, and else at this pace;
  // between those reads only the running packages are read.
  static const _frontSweep = Duration(seconds: 15);
  static const _hiddenSweep = Duration(minutes: 5);
  static const Map<String, Object?> _bundle = {
    'aggregatedNumbers': true,
    'jdState': true,
    'linkGrabberState': true,
    'captchasWaiting': true,
    'downloadProgress': null,
  };
  static const _listenTimeout = Duration(seconds: 35);
  static const _retryPause = Duration(seconds: 5);
  static const _relayPause = Duration(seconds: 30);
  static const _progressEvents =
      r'^downloads\.(LINK|PACKAGE)_UPDATE\.'
      r'(speed|bytesLoaded|bytesTotal|eta|status|statusIconKey)$';

  static const Set<Capability> _capabilities = {
    Capability.startStop,
    Capability.forceStart,
    Capability.remove,
    Capability.removeWithData,
    Capability.queueMove,
    Capability.setLocation,
    Capability.rename,
    Capability.globalSpeedLimits,
    Capability.freeSpace,
    Capability.addLinks,
    Capability.addContainers,
    Capability.linkGrabber,
    Capability.links,
    Capability.captchas,
    Capability.dialogs,
    Capability.extraction,
    Capability.globalStartStop,
    Capability.serverSettings,
    Capability.accounts,
  };

  /// The id of the server profile.
  final String serverId;

  final JdTransport _transport;
  final DateTime Function() _clock;
  var _structure = -1;
  var _packages = const <Map<String, Object?>>[];
  var _toolbar = const <String, Object?>{};
  var _running = const <int>{};
  DateTime? _sweptAt;
  final _links = <int, List<HosterLink>>{};
  final _seenPackages = <int, String>{};
  final _packageOfLink = <int, int>{};
  final _dialogs = <int, ServerDialog>{};
  final _dialogAnswers = <String, Map<String, DialogField>>{};
  final _listeners = <CancelToken>{};
  late final _collector = _Collector(this);
  String? _downloadFolder;
  ({DateTime at, int? bytes})? _freeSpace;
  var _closed = false;

  @override
  Future<ServerInfo> connect() async {
    final [core, revision, folder] = await Future.wait([
      _call('/jd/getCoreRevision'),
      _call('/jd/version'),
      _call('/config/get', [_generalSettings, null, 'DefaultDownloadFolder']),
    ]);
    _downloadFolder = folder is String ? folder : null;
    _structure = -1;
    _collector.markStale();
    return ServerInfo(
      kind: .jdownloader,
      version: '${core is int && core > 0 ? core : revision}',
      capabilities: _capabilities,
      route: _transport.route,
    );
  }

  @override
  Future<Snapshot> poll({PollScope scope = .front}) async {
    final now = _clock();
    final sweptAt = _sweptAt;
    final due =
        sweptAt == null ||
        now.difference(sweptAt) >=
            (scope == .hidden ? _hiddenSweep : _frontSweep);
    final [bundle, counter, dialogs, read] = await Future.wait([
      _call('/polling/poll', [_bundle]),
      _call('$_downloads/getStructureChangeCounter', [_structure]),
      _call('/dialogs/list'),
      // polling/poll counts a package's finished links, not its bytes, and
      // lists only the links transferring now; JDownloader's own sum of a
      // package, mirrors and disabled links included, comes from this read.
      if (!due && _running.isNotEmpty)
        _call('$_downloads/queryPackages', [
          {
            ...packageFields,
            'packageUUIDs': [..._running],
          },
        ])
      else
        Future<Object?>.value(),
    ]);
    final events = {
      for (final event in _maps(bundle))
        event['eventName']: switch (event['eventData']) {
          final Map<Object?, Object?> data => data['data'],
          _ => null,
        },
    };
    final progress = _maps(events['downloadProgress']);
    final running = {for (final package in progress) _uuidOf(package)};
    final restructured = counter is int && counter != -1;
    final sweep =
        restructured ||
        due ||
        !const SetEquality<int>().equals(running, _running);
    if (sweep) {
      final [status, packages] = await Future.wait([
        _call('/toolbar/getStatus'),
        _call('$_downloads/queryPackages', [packageFields]),
      ]);
      _toolbar = status is Map<String, Object?> ? status : const {};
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
      _packages = list;
      _sweptAt = now;
    } else {
      final fresh = {
        for (final package in _maps(read)) _uuidOf(package): package,
      };
      _packages = [
        for (final package in _packages) fresh[_uuidOf(package)] ?? package,
      ];
      _followTransfers(progress);
    }
    _running = running;
    final limit = _toolbar['limitspeed'];
    final downloadLimit = _toolbar['limit'] == true && limit is int && limit > 0
        ? limit
        : null;
    final totals = events['aggregatedNumbers'];
    final collected = await _collector.poll(
      totals,
      events['linkGrabberState'],
      scope,
      now,
      restructured: restructured,
    );
    return Snapshot(
      items: [
        for (final package in _packages)
          packageOf(
            package,
            _links[_uuidOf(package)] ?? const [],
            serverId: serverId,
          ),
        ...collected,
      ],
      stats: ServerStats(
        downloadRate: switch (totals) {
          {'downloadSpeed': final int speed} => speed,
          _ => 0,
        },
        downloadLimit: downloadLimit,
        normalDownloadLimit: downloadLimit,
        freeBytes: await _freeBytes(now),
        downloadsState: _toolbar['pause'] == true
            ? .paused
            : events['jdState'] == 'RUNNING'
            ? .running
            : .stopped,
      ),
      attention: [
        for (final job in _maps(events['captchasWaiting']))
          captchaOf(
            job,
            serverId: serverId,
            now: now,
            packageOfLink: _packageItemOfLink,
          ),
        ...await _dialogsOf(dialogs, now),
      ],
    );
  }

  // Keeps the links that transfer now at the bytes and speed of polling/poll
  // until the next read of the list brings their states.
  void _followTransfers(List<Map<String, Object?>> progress) {
    for (final package in progress) {
      final uuid = _uuidOf(package);
      final links = _links[uuid];
      if (links == null) continue;
      final live = {
        for (final link in _maps(package['links'])) _uuidOf(link): link,
      };
      _links[uuid] = [
        for (final link in links)
          if (live[_intOf(link.id)] case final json?)
            withLiveProgress(link, json)
          else
            link,
      ];
    }
  }

  @override
  Future<ItemDetails> details(ItemId id, {DetailsScope scope = .all}) async {
    final now = _clock();
    if (_inLinkGrabber(id)) return await _collector.details(_intOf(id), now);
    final package = _downloadIdOf(id);
    final [packages, links, archives] = await Future.wait([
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
      _call('/extraction/getArchiveInfo', [
        <int>[],
        [package],
      ]),
    ]);
    final json = _maps(packages).firstOrNull;
    if (json == null) throw ServerError('No package ${id.nativeId}');
    final linkJson = links! as List<Map<String, Object?>>;
    return PackageDetails(
      item: packageOf(json, [
        for (final link in linkJson) linkOf(link, serverId: serverId, now: now),
      ], serverId: serverId),
      archives: await _archivesOf(_maps(archives), linkJson),
    );
  }

  @override
  Future<void> execute(ClientCommand command) async {
    switch (command) {
      case StartItems(:final ids, :final force):
        final (:downloads, :grabber) = _split(ids);
        if (downloads.isNotEmpty) {
          // JDownloader has no start for single packages: enabled links
          // wait for the global start, and resuming lets failed links try
          // again.
          await _call('$_downloads/setEnabled', [true, <int>[], downloads]);
          await _call('$_downloads/resumeLinks', [<int>[], downloads]);
          if (force) {
            await _call('$_downloads/forceDownload', [<int>[], downloads]);
          }
        }
        // Started, collected links move without being enabled, so that those
        // switched off stay off.
        if (grabber.isNotEmpty) await _collector.start(grabber);
      // Nothing downloads in the link grabber, and switching its links off
      // would undo the choice of which of them to start.
      case StopItems(:final ids):
        final downloads = _split(ids).downloads;
        if (downloads.isEmpty) return;
        await _call('$_downloads/setEnabled', [false, <int>[], downloads]);
      case RemoveItems(:final ids, :final deleteData):
        await _inBothLists(ids, (api, packages) {
          return deleteData && api == _downloads
              ? _call('$api/cleanup', [
                  <int>[],
                  packages,
                  'DELETE_ALL',
                  'REMOVE_LINKS_AND_DELETE_FILES',
                  'SELECTED',
                ])
              : _call('$api/removeLinks', [<int>[], packages]);
        });
      case MoveInQueue(:final ids, :final move):
        await _inBothLists(ids, (api, packages) => _move(api, packages, move));
      case SetLocation(:final ids, :final path):
        // JDownloader always moves the files already downloaded.
        await _inBothLists(ids, (api, packages) {
          return _call('$api/setDownloadDirectory', [path, packages]);
        });
      case RenameItem(:final id, :final name):
        await _inBothLists([id], (api, packages) {
          return _call('$api/renamePackage', [packages.single, name]);
        });
      // JDownloader does not upload, so only the download limit applies.
      case SetGlobalSpeedLimits(:final downloadBytesPerSecond):
        if (downloadBytesPerSecond != null) {
          await _setting('DownloadSpeedLimit', downloadBytesPerSecond);
        }
        await _setting(
          'DownloadSpeedLimitEnabled',
          downloadBytesPerSecond != null,
        );
      case ControlDownloads(:final control):
        switch (control) {
          case .start:
            // Starting does not end a pause, which needs its own call.
            await _call('/downloadcontroller/pause', [false]);
            await _call('/downloadcontroller/start');
          case .pause:
            await _call('/downloadcontroller/pause', [true]);
          case .stop:
            await _call('/downloadcontroller/stop');
        }
      case ResetLinks(:final links):
        await _call('$_downloads/resetLinks', [
          _downloadLinksOf(links),
          <int>[],
        ]);
      case ForceLinks(:final links):
        await _call('$_downloads/forceDownload', [
          _downloadLinksOf(links),
          <int>[],
        ]);
      case SetLinksEnabled(:final links, :final enabled):
        await _inBothLists(links, links: true, (api, ids) {
          return _call('$api/setEnabled', [enabled, ids, <int>[]]);
        });
      case SetLinksPriority(:final links, :final priority):
        await _inBothLists(links, links: true, (api, ids) {
          return _call('$api/setPriority', [
            priorityName(priority),
            ids,
            <int>[],
          ]);
        });
      // For packages JDownloader sets only their own priority, so their
      // links are named too.
      case SetPackagesPriority(:final ids, :final priority):
        await _inBothLists(ids, (api, packages) async {
          final links = await _queryLinks('$api/queryLinks', {
            'packageUUIDs': packages,
          });
          return await _call('$api/setPriority', [
            priorityName(priority),
            [for (final link in links) _uuidOf(link)],
            packages,
          ]);
        });
      case SolveCaptcha(:final id, :final text, :final points):
        await _call('/captcha/solve', [
          _intOf(id),
          text ??
              jsonEncode(
                points.length == 1
                    ? {'x': points.single.x, 'y': points.single.y}
                    : {
                        'x': [for (final point in points) point.x],
                        'y': [for (final point in points) point.y],
                      },
              ),
        ]);
      case SkipCaptcha(:final id, :final scope):
        await _call('/captcha/skip', [
          _intOf(id),
          switch (scope) {
            .single => 'SINGLE',
            .host => 'BLOCK_HOSTER',
            .package => 'BLOCK_PACKAGE',
            .all => 'BLOCK_ALL_CAPTCHAS',
            .newImage => 'REFRESH',
          },
        ]);
      case AnswerDialog(:final id, :final answer, :final dontAskAgain):
        await _call('/dialogs/answer', [
          _intOf(id),
          {
            ...command.fields,
            'closereason': answer == .ok ? 'OK' : 'CANCEL',
            'dontshowagainselected': dontAskAgain,
          },
        ]);
        _dialogs.remove(_intOf(id));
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
      case SetJDownloaderOptions(:final options):
        await _setOptions(options);
      case AddPremiumAccount(:final host, :final username, :final password):
        await _call('/accountsV2/addAccount', [host, username, password]);
      case SetAccountsEnabled(:final ids, :final enabled):
        await _call(
          '/accountsV2/${enabled ? 'enableAccounts' : 'disableAccounts'}',
          [_accountIds(ids)],
        );
      case RefreshAccounts(:final ids):
        await _call('/accountsV2/refreshAccounts', [_accountIds(ids)]);
      case RemoveAccounts(:final ids):
        await _call('/accountsV2/removeAccounts', [_accountIds(ids)]);
      case ChangeAccountLogin(:final id, :final username, :final password):
        await _call('/accountsV2/setUserNameAndPassword', [
          int.parse(id),
          username,
          password,
        ]);
      case ReconnectNow():
        await _call('/reconnect/doReconnect');
      case SetDaemonOptions() || UpdateBlocklist():
        throw const Unsupported(.serverSettings);
    }
  }

  @override
  Future<JDownloaderSettings> settings() async {
    final [entries, accounts] = await Future.wait([
      _call('/config/list', [_optionsPattern, false, true, false, false]),
      _call('/accountsV2/listAccounts', [_accountQuery]),
    ]);
    final values = {
      for (final entry in _maps(entries)) entry['key']: entry['value'],
    };
    int number(String key) => switch (values[key]) {
      final num value => value.toInt(),
      _ => 0,
    };
    bool flag(String key) => values[key] == true;
    return JDownloaderSettings(
      options: JDownloaderOptions(
        simultaneousDownloads: number('MaxSimultaneDownloads'),
        perHostDownloads: flag('MaxDownloadsPerHostEnabled')
            ? number('MaxSimultaneDownloadsPerHost')
            : 0,
        speedLimited: flag('DownloadSpeedLimitEnabled'),
        speedLimit: number('DownloadSpeedLimit'),
        useAccounts: flag('UseAvailableAccounts'),
        autoReconnect: flag('AutoReconnectEnabled'),
        clipboardMonitoring: flag('ClipboardMonitored'),
        startAfterMove: flag('LinkgrabberAutoStartEnabled'),
        autoConfirm: flag('LinkgrabberAutoConfirmEnabled'),
      ),
      accounts: [for (final account in _maps(accounts)) accountOf(account)],
      autoConfirmDelay: Duration(milliseconds: number('AutoConfirmDelay')),
    );
  }

  @override
  Future<int?> freeSpaceAt(String path) async {
    try {
      final storage = _maps(await _call('/system/getStorageInfos', [path]));
      final free = storage.firstOrNull?['free'];
      return free is int ? free : null;
    } on ServerError {
      return null;
    }
  }

  @override
  Future<List<String>> accountHosts() async => [
    for (final host
        in (await _call('/accountsV2/listPremiumHoster') as List<Object?>? ??
            const []))
      if (host is String) host,
  ];

  @override
  Future<AddResult> add(AddRequest request) async {
    switch (request) {
      case AddLinks(:final checked?):
        await _addChecked(request, checked);
      case AddLinks():
        await _addLinks(request);
      case AddContainer(:final content, :final type, :final destination):
        // Adding a container takes neither a folder nor a start, and its
        // links carry no job id: the packages it makes are those that were
        // not in the link grabber once earlier crawls were over, and they
        // get both after its own.
        final settle = destination != null || !request.startPaused;
        if (settle) await _collected();
        final before = settle ? await _grabberPackages() : null;
        final job = await _call('$_grabber/addContainer', [
          type.name,
          'data:application/${type.name};base64,${base64.encode(content)}',
        ]);
        if (before == null) break;
        await _collected(job);
        final added = (await _grabberPackages()).difference(before).toList();
        if (added.isEmpty) break;
        if (destination != null) {
          await _call('$_grabber/setDownloadDirectory', [destination, added]);
        }
        if (!request.startPaused) {
          await _call('$_grabber/moveToDownloadlist', [<int>[], added]);
        }
      case AddMagnet():
        throw const Unsupported(.addMagnet);
      case AddTorrentFile():
        throw const Unsupported(.addTorrentFile);
    }
    return const AddResult();
  }

  Future<void> _addLinks(AddLinks request) async {
    final AddLinks(:links, :packageName, :destination) = request;
    final job = await _call('$_grabber/addLinks', [
      {
        'links': links.join('\n'),
        'packageName': ?packageName,
        'destinationFolder': ?destination,
        'extractPassword': ?request.archivePassword,
        // Otherwise JDownloader's own rules may replace the chosen name and
        // folder.
        'overwritePackagizerRules': packageName != null || destination != null,
        'autostart': !request.startPaused,
        'assignJobID': true,
      },
    ]);
    // Asked to start, the links are not shown as waiting for a start while
    // JDownloader confirms them.
    if (job case {'id': final int id} when !request.startPaused) {
      _collector.hide(id, until: _clock().add(_startingAdd));
    }
  }

  Future<Set<int>> _grabberPackages() async => {
    for (final package in _maps(
      await _call('$_grabber/queryPackages', [<String, Object?>{}]),
    ))
      _uuidOf(package),
  };

  // The links of a crawl reach the link grabber's packages only after it,
  // which is waited for [checks] times at most; without a job, for every
  // crawl. Returns whether the crawls are over.
  Future<bool> _collected([Object? job, int checks = _crawlChecks]) async {
    final jobIds = [if (job case {'id': final int id}) id];
    for (var check = 0; check < checks; check++) {
      // A crawl just asked for may not have begun yet.
      if (job != null || check > 0) await Future<void>.delayed(_crawlCheck);
      final [jobs, collecting] = await Future.wait([
        _call('$_grabber/queryLinkCrawlerJobs', [
          {'jobIds': jobIds},
        ]),
        _call('$_grabber/isCollecting'),
      ]);
      if (collecting != true &&
          !_maps(jobs).any((job) => job['crawling'] == true)) {
        return true;
      }
    }
    return false;
  }

  // The links of a check stay out of the list until the review ends.
  @override
  Future<String> checkLinks(List<Uri> links) async {
    final job = await _call('$_grabber/addLinks', [
      {'links': links.join('\n'), 'autostart': false, 'assignJobID': true},
    ]);
    if (job case {'id': final int id}) {
      _collector.hide(id);
      return '$id';
    }
    throw const ProtocolError('No job for the check');
  }

  @override
  Future<LinkGrabberSnapshot> checked(String check) async {
    final now = _clock();
    final job = int.parse(check);
    // A client made for a new connection learns of the check here.
    _collector.hide(job);
    final [jobs, found] = await Future.wait([
      _call('$_grabber/queryLinkCrawlerJobs', [
        {
          'jobIds': [job],
          'collectorInfo': true,
        },
      ]),
      _queryLinks('$_grabber/queryLinks', {
        'jobUUIDs': [job],
        'availability': true,
        'bytesTotal': true,
        'host': true,
        'url': true,
      }),
    ]);
    final links = found! as List<Map<String, Object?>>;
    final packages = {for (final link in links) _packageUuidOf(link)};
    final state = _maps(jobs).firstOrNull ?? const {};
    return LinkGrabberSnapshot(
      packages: packages.isEmpty
          ? const []
          : _grabberPackagesOf(
              _maps(
                await _call('$_grabber/queryPackages', [
                  {
                    'packageUUIDs': [...packages],
                    'bytesTotal': true,
                    'hosts': true,
                    'saveTo': true,
                  },
                ]),
              ),
              links,
              now,
            ),
      // A job that has not begun yet shows neither flag nor count.
      collecting:
          state['crawling'] == true ||
          state['checking'] == true ||
          (links.isEmpty && (state['crawled'] ?? 0) == 0),
    );
  }

  @override
  Future<void> dropCheck(String check) async {
    final job = int.parse(check);
    try {
      // A check still going would hand links over after the removal; those
      // on their way when it stops still arrive.
      await _call('$_grabber/abort', [job]);
      await _collected({'id': job});
      final links = [
        for (final link in await _linksOfCheck(check)) _uuidOf(link),
      ];
      if (links.isEmpty) return;
      await _call('$_grabber/removeLinks', [links, <int>[]]);
    } finally {
      _collector.release(job);
    }
  }

  // Links the check had not reached when the review ended are taken along
  // once it is over. A check still going after the wait is stopped, as what
  // it found later would arrive without the choices; one that found nothing
  // gives way to the plain add, whose choices reach what is found later.
  Future<void> _addChecked(AddLinks request, CheckedLinks checked) async {
    final id = int.parse(checked.check);
    try {
      await _addCheckedLinks(request, checked, id);
    } finally {
      _collector.release(id);
    }
  }

  Future<void> _addCheckedLinks(
    AddLinks request,
    CheckedLinks checked,
    int id,
  ) async {
    if (!await _collected({'id': id}, _linkCheckChecks)) {
      await _call('$_grabber/abort', [id]);
      await _collected({'id': id});
    }
    final found = await _linksOfCheck(checked.check);
    if (found.isEmpty) return await _addLinks(request);
    final skipped = {for (final id in checked.skipped) _intOf(id)};
    final kept = <int>[];
    final left = <int>[];
    final packages = <int>{};
    for (final link in found) {
      if (skipped.contains(_uuidOf(link))) {
        left.add(_uuidOf(link));
      } else {
        kept.add(_uuidOf(link));
        packages.add(_packageUuidOf(link));
      }
    }
    if (left.isNotEmpty) await _call('$_grabber/removeLinks', [left, <int>[]]);
    if (kept.isEmpty) return;
    for (final MapEntry(key: id, value: name) in checked.packageNames.entries) {
      await _call('$_grabber/renamePackage', [_intOf(id), name]);
    }
    if (request.destination case final folder?) {
      await _call('$_grabber/setDownloadDirectory', [
        folder,
        [...packages],
      ]);
    }
    if (request.archivePassword case final password?) {
      // Set on each archive of the links, as the add itself would, and not
      // on the list of passwords JDownloader tries for every archive.
      final archives = await _call('/extraction/getArchiveInfo', [
        kept,
        <int>[],
      ]);
      for (final archive in _maps(archives)) {
        await _call('/extraction/setArchiveSettings', [
          archive['archiveId'],
          {
            'passwords': [password],
          },
        ]);
      }
    }
    if (!request.startPaused) {
      await _call('$_grabber/moveToDownloadlist', [kept, <int>[]]);
    }
  }

  Future<List<Map<String, Object?>>> _linksOfCheck(String check) =>
      _queryLinks('$_grabber/queryLinks', {
        'jobUUIDs': [int.parse(check)],
      });

  List<LinkGrabberPackage> _grabberPackagesOf(
    List<Map<String, Object?>> packages,
    List<Map<String, Object?>> links,
    DateTime now,
  ) {
    final linksOfPackage = groupBy(links, _packageUuidOf);
    return [
      for (final package in packages)
        LinkGrabberPackage(
          id: ItemId(serverId, '$linkGrabberPrefix${package['uuid']}'),
          name: package['name'] as String? ?? '',
          links: [
            for (final link in [...?linksOfPackage[_uuidOf(package)]])
              linkOf(link, serverId: serverId, now: now, inLinkGrabber: true),
          ],
          sizeBytes: switch (package['bytesTotal']) {
            final int bytes when bytes >= 0 => bytes,
            _ => null,
          },
          savePath: package['saveTo'] as String?,
          hosts: [...?(package['hosts'] as List?)?.whereType<String>()],
        ),
    ];
  }

  @override
  Future<Uint8List> captchaImage(ItemId id) async {
    const marker = ';base64,';
    final image = await _call('/captcha/get', [_intOf(id)]);
    // JDownloader leaves out the "data:" of the data URL for some formats.
    if (image case final String url when url.contains(marker)) {
      return base64.decode(url.substring(url.indexOf(marker) + marker.length));
    }
    throw const ProtocolError('No captcha image');
  }

  @override
  Future<void> keepCaptchaAlive(ItemId id) =>
      _call('/captcha/keepAlive', [_intOf(id)]);

  // It also tells after each new subscription to JDownloader's events, as
  // changes before it are not reported. Long polls only go straight to the
  // device; through the relay the stream stays silent and polling alone keeps
  // the data fresh.
  @override
  Stream<void> changes() {
    final cancel = CancelToken();
    late final StreamController<void> controller;
    // Cancelling ends a pause at once, so the stream closes without delay.
    Future<void> pause(Duration duration) =>
        Future.any([Future<void>.delayed(duration), cancel.whenCancel]);
    Future<void> listen() async {
      int? subscription;
      while (!_closed && !cancel.isCancelled) {
        try {
          if (!_transport.reachesDevice) {
            await pause(_relayPause);
            continue;
          }
          if (subscription == null) {
            subscription = await _subscribe(cancel);
            controller.add(null);
          }
          final events = await _transport.call(
            '/events/listen',
            [subscription],
            timeout: _listenTimeout,
            cancelToken: cancel,
          );
          if (events is List && events.isNotEmpty) controller.add(null);
        } on JdError catch (error) {
          // An unknown subscription has expired; JDownloader drops those
          // that nobody listened to for two minutes.
          if (error.type == 'FILE_NOT_FOUND') {
            subscription = null;
          } else {
            await pause(_retryPause);
          }
        } on Unauthorized catch (error) {
          controller.addError(error);
          // Unsubscribing would be refused as well.
          subscription = null;
          break;
        } on ClientFailure {
          await pause(_retryPause);
        }
      }
      if (subscription != null && !_closed) {
        unawaited(
          _transport
              .call('/events/unsubscribe', [subscription])
              .then((_) {}, onError: (Object _) {}),
        );
      }
      await controller.close();
    }

    controller = StreamController<void>(
      onListen: () {
        _listeners.add(cancel);
        unawaited(listen());
      },
      onCancel: () {
        _listeners.remove(cancel);
        cancel.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Future<void> close() async {
    _closed = true;
    for (final listener in _listeners) {
      listener.cancel();
    }
    await _transport.close();
  }

  Future<int> _subscribe(CancelToken cancel) async {
    final response = await _transport.call('/events/subscribe', [
      [
        r'^downloads\.',
        r'^downloadwatchdog\.',
        r'^linkcollector\.',
        r'^captchas\.',
        r'^dialogs\.',
      ],
      // Progress of running links arrives every second; polling covers it.
      [_progressEvents],
    ], cancelToken: cancel);
    if (response case {'subscriptionid': final int id}) return id;
    throw const ProtocolError('No subscription id');
  }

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
    _packageOfLink
      ..clear()
      ..addAll({
        for (final MapEntry(key: package, value: links) in _links.entries)
          for (final link in links) _intOf(link.id): package,
      });
  }

  ItemId? _packageItemOfLink(int link) => switch (_packageOfLink[link]) {
    final int package => ItemId(serverId, '$package'),
    _ => null,
  };

  Future<int?> _freeBytes(DateTime now) async {
    final folder = _downloadFolder;
    final known = _freeSpace;
    if (folder == null) return null;
    if (known != null && now.difference(known.at) < _freeSpaceAge) {
      return known.bytes;
    }
    final bytes = await freeSpaceAt(folder);
    _freeSpace = (at: now, bytes: bytes);
    return bytes;
  }

  Future<List<ServerDialog>> _dialogsOf(Object? ids, DateTime now) async {
    final open = [...?(ids as List?)?.whereType<int>()];
    _dialogs.removeWhere((id, _) => !open.contains(id));
    for (final id in open.where((id) => !_dialogs.containsKey(id))) {
      try {
        final json = await _call('/dialogs/get', [id, false, true]);
        if (json is! Map<String, Object?>) continue;
        _dialogs[id] = dialogOf(
          id,
          json,
          serverId: serverId,
          now: now,
          answer: await _answerOf(json['type'] as String? ?? ''),
        );
      } on ServerError {
        // Answered or expired after the list was read.
      }
    }
    return [for (final id in open) ?_dialogs[id]];
  }

  Future<Map<String, DialogField>> _answerOf(String type) async {
    if (_dialogAnswers[type] case final known?) return known;
    final info = await _call('/dialogs/getTypeInfo', [type]);
    final fields = info is Map ? info['in'] : null;
    return _dialogAnswers[type] = {
      if (fields is Map<String, Object?>)
        for (final MapEntry(:key, :value) in fields.entries)
          key: DialogField(
            name: key,
            type: '$value',
            options: dialogAnswerFlags.contains(key)
                ? const []
                : await _optionsOf('$value'),
          ),
    };
  }

  Future<List<DialogOption>> _optionsOf(String type) async {
    final enumClass = enumClassOf(type);
    if (enumClass == null) return const [];
    try {
      return [
        for (final option in _maps(
          await _call('/config/listEnum', [enumClass]),
        ))
          if (option['name'] case final String name)
            DialogOption(
              value: name,
              label: option['label'] as String? ?? name,
            ),
      ];
    } on ServerError {
      return const [];
    }
  }

  Future<List<PackageArchive>> _archivesOf(
    List<Map<String, Object?>> archives,
    List<Map<String, Object?>> links,
  ) async {
    if (archives.isEmpty) return const [];
    final settings = {
      for (final json in _maps(
        await _call('/extraction/getArchiveSettings', [
          [for (final archive in archives) archive['archiveId']],
        ]),
      ))
        json['archiveId']: json,
    };
    final extraction = {
      for (final link in links) link['name']: link['extractionStatus'],
    };
    return [
      for (final archive in archives)
        archiveOf(archive, settings[archive['archiveId']], extraction),
    ];
  }

  Future<void> _move(String api, List<int> chosen, QueueMove move) async {
    final order = [
      for (final package in _maps(await _call('$api/queryPackages', [{}])))
        _uuidOf(package),
    ];
    final selected = order.where(chosen.contains).toList();
    final others = order.whereNot(chosen.contains).toList();
    if (selected.isEmpty) return;
    int before(int package) =>
        order.takeWhile((id) => id != package).whereNot(chosen.contains).length;
    final position = switch (move) {
      .top => 0,
      .up => max(before(selected.first) - 1, 0),
      .down => min(before(selected.last) + 1, others.length),
      .bottom => others.length,
    };
    await _call('$api/movePackages', [
      selected,
      if (position == 0) _top else others[position - 1],
    ]);
  }

  Future<void> _setting(
    String key,
    Object value, [
    String settings = _generalSettings,
  ]) => _call('/config/set', [settings, null, key, value]);

  Future<void> _setOptions(JDownloaderOptions options) async {
    if (options.simultaneousDownloads case final count?) {
      await _setting('MaxSimultaneDownloads', count);
    }
    if (options.perHostDownloads case final count?) {
      if (count > 0) await _setting('MaxSimultaneDownloadsPerHost', count);
      await _setting('MaxDownloadsPerHostEnabled', count > 0);
    }
    if (options.speedLimit case final limit?) {
      await _setting('DownloadSpeedLimit', limit);
    }
    if (options.speedLimited case final limited?) {
      await _setting('DownloadSpeedLimitEnabled', limited);
    }
    if (options.useAccounts case final use?) {
      await _setting('UseAvailableAccounts', use);
    }
    if (options.autoReconnect case final reconnect?) {
      await _setting('AutoReconnectEnabled', reconnect, _reconnectSettings);
    }
    if (options.clipboardMonitoring case final watch?) {
      await _setting('ClipboardMonitored', watch, _windowSettings);
    }
    if (options.startAfterMove case final start?) {
      await _setting('LinkgrabberAutoStartEnabled', start, _grabberSettings);
    }
    if (options.autoConfirm case final confirm?) {
      await _setting(
        'LinkgrabberAutoConfirmEnabled',
        confirm,
        _grabberSettings,
      );
    }
  }

  static List<int> _accountIds(List<String> ids) => [
    for (final id in ids) int.parse(id),
  ];

  Future<void> _inBothLists(
    List<ItemId> ids,
    Future<Object?> Function(String api, List<int> ids) call, {
    bool links = false,
  }) async {
    final (:downloads, :grabber) = _split(ids);
    await Future.wait([
      if (downloads.isNotEmpty) call(_downloads, downloads),
      if (grabber.isNotEmpty) call(_grabber, grabber),
    ]);
    if (grabber.isEmpty) return;
    if (links) {
      _collector.touchLinks(grabber);
    } else {
      _collector.touch(grabber);
    }
  }

  // Links waiting in the link grabber have nothing to reset or force yet.
  List<int> _downloadLinksOf(List<ItemId> ids) {
    final (:downloads, :grabber) = _split(ids);
    if (grabber.isNotEmpty) throw const Unsupported(.links);
    return downloads;
  }

  int _downloadIdOf(ItemId id) => _downloadLinksOf([id]).single;

  static ({List<int> downloads, List<int> grabber}) _split(List<ItemId> ids) {
    final downloads = <int>[];
    final grabber = <int>[];
    for (final id in ids) {
      (_inLinkGrabber(id) ? grabber : downloads).add(_intOf(id));
    }
    return (downloads: downloads, grabber: grabber);
  }

  static bool _inLinkGrabber(ItemId id) =>
      id.nativeId.startsWith(linkGrabberPrefix);

  static int _intOf(ItemId id) => int.parse(
    _inLinkGrabber(id)
        ? id.nativeId.substring(linkGrabberPrefix.length)
        : id.nativeId,
  );

  static int _uuidOf(Map<String, Object?> json) => json['uuid']! as int;

  static int _packageUuidOf(Map<String, Object?> json) =>
      json['packageUUID']! as int;

  static List<Map<String, Object?>> _maps(Object? value) => [
    if (value is List)
      for (final element in value)
        if (element is Map<String, Object?>) element,
  ];
}
