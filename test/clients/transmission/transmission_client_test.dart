import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/torrent_file/torrent_metainfo.dart';
import 'package:peercat/clients/transmission/rpc_names.dart';
import 'package:peercat/clients/transmission/torrent_fields.dart';
import 'package:peercat/clients/transmission/transmission_client.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/intake_item.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/domain/server_settings.dart';

import '../http/connection_failures.dart';
import 'fixture_adapter.dart';

// The fixtures were recorded from linuxserver/transmission 3.00, 4.0.6 and
// 4.1.3 in Docker, seeding and downloading invented torrents among
// themselves through a local tracker.
const _album = '561ca48300855bdf016f619c0f83267cb459dd59';
const _single = '9f98b8a4ebf759bd884524d9884fd0121b8ab9fa';
const _swarm = '18aacbd08521427bb320101e037290773e07686b';
const _missing = '371ed0dc86b9c37d9bad128c57e6b1a0a91b879e';
const _queued = '795db022591f60f977d3d3c9d4be6bcad3001032';
const _trackerError = '8ae90d4db0cb69ecfc5bb8bd28a6ac14b4fe3346';
const _gone = '7ae3768c16c3599cde835fd787cf2cc0dd59ed5f';
const _finished = 'b02633fe1be7b9cf5c64b2a3fd44c2bd76866535';
const _big = '2ba207206089f7717d7ecfbce6c95664a1945f95';
const _padded = 'ec4112645a1e6a218d8d3e1cda95856f97413a22';
const _nowhere = '0123456789abcdef0123456789abcdef01234567';

ItemId _id(String hash) => ItemId('server-1', hash);

Uint8List _torrent(String name) =>
    File('test/fixtures/transmission/torrents/$name.torrent').readAsBytesSync();

final class _Daemon {
  const new(this.version, this.port, {required this.jsonRpc});

  final String version;
  final int port;
  final bool jsonRpc;

  Uri get address => Uri.parse('http://127.0.0.1:$port/transmission/rpc');

  String name(String snake, String legacy) => jsonRpc ? snake : legacy;
}

const _v300 = _Daemon('3.00', 19091, jsonRpc: false);
const _v406 = _Daemon('4.0.6', 19092, jsonRpc: false);
const _v413 = _Daemon('4.1.3', 19093, jsonRpc: true);
const List<_Daemon> _daemons = [_v300, _v406, _v413];

/// A client replaying one recorded scenario.
final class _Replay {
  new(_Daemon daemon, String scenario, {String? password, List<Uri>? addresses})
    : this.of(
        daemon,
        FixtureAdapter.load('${daemon.version}/$scenario').exchanges,
        password: password,
        addresses: addresses,
      );

  /// Replays [exchanges] taken from recordings.
  new of(
    this.daemon,
    List<Map<String, Object?>> exchanges, {
    String? password,
    List<Uri>? addresses,
  }) : adapter = FixtureAdapter(exchanges) {
    client = TransmissionClient(
      serverId: 'server-1',
      connection: TransmissionConnection(
        addresses: addresses ?? [daemon.address],
        username: 'peercat',
      ),
      password: password,
      onRoute: (route, state) => routes.add((route, state)),
      adapter: adapter,
      clock: () => now,
    );
  }

  /// The routes tried as the client connected, in order.
  final routes = <(String, RouteState)>[];

  final _Daemon daemon;
  final FixtureAdapter adapter;
  late final TransmissionClient client;
  DateTime now = DateTime.utc(2026, 10, 20, 12);

  /// The calls sent so far, batches flattened, methods in snake_case and
  /// parameters as sent.
  List<({String method, Map<String, Object?> params})> get calls => [
    for (final request in adapter.requests)
      for (final call in request is List ? request : [request])
        if (call is Map<String, Object?>)
          (
            method: '${call['method']}'.replaceAll('-', '_'),
            params:
                (call['params'] ?? call['arguments'] ?? const {})
                    as Map<String, Object?>,
          ),
  ];

  List<Map<String, Object?>> paramsOf(String method) => [
    for (final call in calls)
      if (call.method == method) call.params,
  ];

  void advance(Duration duration) => now = now.add(duration);

  Future<void> finish() async {
    await client.close();
    expect(adapter.finished, isTrue, reason: 'Recorded requests not sent');
  }
}

/// Numbers the legacy tags of exchanges taken from recordings in the order
/// the client gives them; a retry after 409 keeps its call's tag.
List<Map<String, Object?>> _renumbered(List<Map<String, Object?>> exchanges) {
  Object? previous;
  var tag = 0;
  return [
    for (final exchange in exchanges)
      () {
        final copy = jsonDecode(jsonEncode(exchange)) as Map<String, Object?>;
        final request = (copy['request']! as Map)['body']! as Map;
        if (!request.containsKey('tag')) return copy;
        if (request['tag'] != previous) tag++;
        previous = request['tag'];
        request['tag'] = tag;
        final response = (copy['response']! as Map)['body'];
        if (response is Map && response.containsKey('tag')) {
          response['tag'] = tag;
        }
        return copy;
      }(),
  ];
}

Map<String, DownloadItem> _byHash(Snapshot snapshot) => {
  for (final item in snapshot.items) item.id.nativeId: item,
};

TorrentExtras _extras(DownloadItem item) => item.extras as TorrentExtras;

/// What the recorded command sequence observed along the way.
typedef _CommandResults = ({
  TorrentOptions limited,
  List<List<TorrentTracker>> trackers,
  List<ServerStats> stats,
});

/// Runs the command sequence that every version recorded alike.
Future<_CommandResults> _runCommands(_Replay replay) async {
  final client = replay.client;
  final info = await client.connect();
  await client.execute(StartItems([_id(_missing)], force: true));
  await client.execute(MoveInQueue([_id(_missing)], .top));
  await client.execute(MoveInQueue([_id(_missing)], .bottom));
  await client.execute(SetLabels([_id(_single)], const {'linux', 'iso'}));
  await client.execute(
    SetLocation([_id(_single)], '/downloads/complete', moveData: false),
  );
  await client.execute(RenameItem(_id(_single), 'peercat-renamed.iso'));
  await client.execute(RenameItem(_id(_single), 'peercat-single.iso'));
  await client.execute(
    RenameTorrentPath(
      _id(_album),
      'Peercat Sample Album/cover.jpg',
      'front.jpg',
    ),
  );
  await client.execute(
    RenameTorrentPath(
      _id(_album),
      'Peercat Sample Album/front.jpg',
      'cover.jpg',
    ),
  );
  await client.execute(
    SetTorrentOptions(
      [_id(_single)],
      downloadLimited: true,
      downloadLimit: 100000,
      ratioMode: .custom,
      ratioLimit: 1.5,
      idleMode: .unlimited,
      peerLimit: 40,
      priority: .high,
      honorsSessionLimits: false,
    ),
  );
  final limited = (await client.details(_id(_single))).options;
  await client.execute(
    SetTorrentOptions(
      [_id(_single)],
      downloadLimited: false,
      ratioMode: .global,
      idleMode: .global,
      peerLimit: 50,
      priority: .normal,
      honorsSessionLimits: true,
    ),
  );
  if (info.capabilities.contains(Capability.bandwidthGroups)) {
    await client.execute(SetTorrentOptions([_id(_single)], group: ''));
  }
  final trackers = <List<TorrentTracker>>[];
  await client.execute(
    AddTrackers(_id(_album), const ['http://tracker:6969/extra/announce']),
  );
  trackers.add((await client.details(_id(_album))).trackers);
  await client.execute(
    ReplaceTracker(
      _id(_album),
      trackers.last.last.id,
      'http://tracker:6969/other/announce',
    ),
  );
  trackers.add((await client.details(_id(_album))).trackers);
  await client.execute(RemoveTrackers(_id(_album), [trackers.last.last.id]));
  trackers.add((await client.details(_id(_album))).trackers);
  final stats = <ServerStats>[];
  await client.execute(
    const SetGlobalSpeedLimits(downloadBytesPerSecond: 1000000),
  );
  stats.add((await client.poll()).stats);
  await client.execute(const SetAlternativeSpeed(enabled: true));
  replay.advance(const Duration(seconds: 2));
  stats.add((await client.poll()).stats);
  await client.execute(const SetAlternativeSpeed(enabled: false));
  await client.execute(
    const SetGlobalSpeedLimits(uploadBytesPerSecond: 400000),
  );
  await client.execute(ReannounceItems([_id(_swarm)]));
  await client.execute(const ControlDownloads(.stop));
  await client.execute(const ControlDownloads(.start));
  await replay.finish();
  return (limited: limited, trackers: trackers, stats: stats);
}

void main() {
  group('connect', () {
    for (final daemon in _daemons) {
      final dialect = daemon.jsonRpc ? 'JSON-RPC' : 'legacy';
      test('picks the $dialect dialect of ${daemon.version} through the '
          '409 handshake', () async {
        final replay = _Replay(daemon, 'connect');

        final info = await replay.client.connect();

        expect(info.kind, ClientKind.transmission);
        expect(info.version, startsWith(daemon.version));
        expect(info.route, '${daemon.address}');
        final [probe, retry] = replay.adapter.requests;
        expect(probe, containsPair('jsonrpc', '2.0'));
        expect(
          replay.adapter.exchanges.first['response'],
          containsPair('status', 409),
        );
        if (daemon.jsonRpc) {
          expect(retry, probe);
        } else {
          expect(retry, containsPair('method', 'session-get'));
          expect(retry, containsPair('tag', 1));
        }
        await replay.finish();
      });
    }

    test('offers bandwidth groups from 4.0 and sequential download from '
        '4.1', () async {
      final capabilities = [
        for (final daemon in _daemons)
          (await _Replay(daemon, 'connect').client.connect()).capabilities,
      ];

      expect(
        [
          for (final set in capabilities)
            set.contains(Capability.bandwidthGroups),
        ],
        [false, true, true],
      );
      expect(
        [
          for (final set in capabilities)
            set.contains(Capability.sequentialDownload),
        ],
        [false, false, true],
      );
      expect(
        capabilities.first,
        containsAll(const <Capability>{
          .startStop,
          .labels,
          .files,
          .trackers,
          .addMagnet,
          .addTorrentFile,
        }),
      );
      expect(capabilities.first, isNot(contains(Capability.addLinks)));
    });

    test('tries the next address when one does not answer', () async {
      final dead = Uri.parse('http://127.0.0.1:1/transmission/rpc');
      final replay = _Replay(
        _v413,
        'connect',
        addresses: [dead, _v413.address],
      );
      replay.adapter.deadPorts.add(1);

      final info = await replay.client.connect();

      expect(info.route, '${_v413.address}');
      expect(replay.routes, [
        ('$dead', RouteState.trying),
        ('$dead', RouteState.failed),
        ('${_v413.address}', RouteState.trying),
        ('${_v413.address}', RouteState.answered),
      ]);
      await replay.finish();
    });

    test('reports Unreachable when no address answers', () async {
      final replay = _Replay(_v413, 'connect');
      replay.adapter.deadPorts.add(_v413.port);

      await expectLater(replay.client.connect(), throwsA(isA<Unreachable>()));
    });

    for (final daemon in _daemons) {
      test('reports a wrong password on ${daemon.version} as Unauthorized '
          'without trying again', () async {
        final replay = _Replay(daemon, 'unauthorized', password: 'wrong');

        await expectLater(
          replay.client.connect(),
          throwsA(isA<Unauthorized>()),
        );
        expect(replay.adapter.requests, hasLength(1));
        await replay.finish();
      });
    }

    test('passes on what 3.00 says about a refused IP address', () async {
      final replay = _Replay(_v300, 'ip-whitelist');

      await expectLater(
        replay.client.connect(),
        throwsA(
          isA<ServerError>().having(
            (error) => error.message,
            'message',
            contains('Either disable the IP address whitelist'),
          ),
        ),
      );
      await replay.finish();
    });

    test('reports the bare 403 of 4.1 as Unauthorized', () async {
      final replay = _Replay(_v413, 'ip-whitelist');

      await expectLater(replay.client.connect(), throwsA(isA<Unauthorized>()));
      await replay.finish();
    });

    for (final daemon in [_v300, _v413]) {
      test('passes on what ${daemon.version} says about an unknown host '
          'name, without HTML', () async {
        final replay = _Replay(daemon, 'host-whitelist');

        await expectLater(
          replay.client.connect(),
          throwsA(
            isA<ServerError>().having(
              (error) => error.message,
              'message',
              allOf(
                startsWith('421: Misdirected Request'),
                contains('the hostname was unrecognized'),
                isNot(contains('<')),
              ),
            ),
          ),
        );
        await replay.finish();
      });
    }

    test('refuses daemons older than 3.00', () async {
      // Invented from the 3.00 recording: 2.94 reports only RPC version 15.
      final recorded = FixtureAdapter.load('3.00/connect').exchanges;
      final adapter = FixtureAdapter([
        recorded[0],
        {
          'request': recorded[1]['request'],
          'response': {
            'status': 200,
            'headers': {'content-type': 'application/json'},
            'body': {
              'arguments': {'rpc-version': 15, 'version': '2.94 (d8e60ee44f)'},
              'result': 'success',
              'tag': 1,
            },
          },
        },
      ]);
      final client = TransmissionClient(
        serverId: 'server-1',
        connection: TransmissionConnection(
          addresses: [_v300.address],
          username: 'peercat',
        ),
        adapter: adapter,
      );

      await expectLater(
        client.connect(),
        throwsA(
          isA<ServerError>().having(
            (error) => error.message,
            'message',
            contains('2.94'),
          ),
        ),
      );
      await expectLater(client.poll(), throwsStateError);
    });
  });

  group('poll', () {
    for (final daemon in _daemons) {
      test('on ${daemon.version} follows the full list with recently active '
          'changes and removals, and resyncs after a gap', () async {
        final replay = _Replay(daemon, 'poll');
        final client = replay.client;
        await client.connect();

        final first = _byHash(await client.poll());
        await client.execute(StopItems([_id(_album)]));
        await client.execute(RemoveItems([_id(_queued)], deleteData: false));
        replay.advance(const Duration(seconds: 2));
        final second = _byHash(await client.poll());
        final added = await client.add(
          AddTorrentFile(_torrent('peercat-queued.bin')),
        );
        replay.advance(const Duration(seconds: 2));
        final third = _byHash(await client.poll());
        await client.execute(StartItems([_id(_album)]));
        replay.advance(const Duration(seconds: 50));
        final fourth = _byHash(await client.poll());

        expect(first, hasLength(9));
        expect(first[_album]!.state, ItemState.seeding);
        final kept = [
          for (final MapEntry(:key, :value) in second.entries)
            if (identical(value, first[key])) key,
        ];
        expect(kept, isNotEmpty, reason: 'idle torrents');
        expect(kept, isNot(contains(_album)));
        expect(second.keys, isNot(contains(_queued)));
        expect(_extras(second[_album]!).status, TorrentStatus.stopped);
        expect(
          second[_album]!.state,
          ItemState.stopped,
          reason: 'complete, but stopped before its seeding limit',
        );
        expect(second[_album]!.name, 'Peercat Sample Album');
        expect(added.id, _id(_queued));
        expect(third[_queued]!.name, 'peercat-queued.bin');
        expect(
          _extras(third[_queued]!).serverNumber,
          isNot(_extras(first[_queued]!).serverNumber),
        );
        expect(fourth, hasLength(9));
        expect(fourth[_album]!.state, ItemState.seeding);

        final lists = replay.paramsOf('torrent_get');
        final recent = daemon.name('recently_active', 'recently-active');
        expect(lists[0], isNot(contains('ids')));
        expect(lists[0], containsPair('format', 'table'));
        expect(lists[1], containsPair('ids', recent));
        expect(
          lists[1]['fields'],
          isNot(contains(daemon.name('total_size', 'totalSize'))),
        );
        expect(lists[2], containsPair('ids', recent));
        expect(lists[3], containsPair('ids', [_queued]));
        expect(lists[3]['fields'], contains('name'));
        expect(lists[4], isNot(contains('ids')));
        expect(replay.paramsOf('torrent_stop').single['ids'], [_album]);
        await replay.finish();
      });
    }

    test('on 4.1 asks for the list, the numbers and the free space in one '
        'batch', () async {
      final replay = _Replay(_v413, 'poll');
      await replay.client.connect();

      final snapshot = await replay.client.poll();

      final [_, _, batch] = replay.adapter.requests;
      expect(
        [for (final call in batch! as List) (call as Map)['method']],
        ['torrent_get', 'session_stats', 'session_get', 'free_space'],
      );
      expect(snapshot.stats.freeBytes, greaterThan(0));
    });

    test('reports limits in bytes per second, the alternative speed and '
        'the free space', () async {
      final results = await _runCommands(_Replay(_v300, 'commands'));
      final [limited, alternative] = results.stats;

      expect(limited.downloadLimit, 1000000);
      expect(limited.uploadLimit, isNull);
      expect(limited.alternativeSpeed, isFalse);
      expect(limited.freeBytes, greaterThan(0));
      expect(alternative.alternativeSpeed, isTrue);
      expect(alternative.downloadLimit, 50000);
      expect(alternative.uploadLimit, 20000);
      expect(alternative.normalDownloadLimit, 1000000);
      expect(alternative.normalUploadLimit, isNull);
    });

    test('reports what the daemon moved since it started and in all, in '
        'both dialects', () async {
      for (final (version, session, allTime) in [
        (_v300, (30174486, 5710000, 5, 369, 1), (30174486, 5710000, 5, 369, 1)),
        (_v413, (2850816, 22960020, 0, 368, 1), (2850816, 22960020, 0, 515, 2)),
      ]) {
        final replay = _Replay(version, 'poll');
        await replay.client.connect();
        final stats = (await replay.client.poll()).stats;

        (int, int, int, int, int) numbers(TransferTotals? totals) => (
          totals!.downloadedBytes,
          totals.uploadedBytes,
          totals.filesAdded,
          totals.active.inSeconds,
          totals.starts,
        );
        expect(numbers(stats.sessionTotals), session, reason: '$version');
        expect(numbers(stats.allTimeTotals), allTime, reason: '$version');
      }
    });

    test('resyncs the full list after the daemon restarts', () async {
      final replay = _Replay(_v413, 'restart');
      await replay.client.connect();
      await replay.client.poll();

      replay.advance(const Duration(seconds: 2));
      final delta = await replay.client.poll();
      replay.advance(const Duration(seconds: 2));
      final full = await replay.client.poll();

      final sessionIds = {
        for (final exchange in replay.adapter.exchanges)
          (exchange['request']! as Map)['session_id'],
      };
      expect(sessionIds, hasLength(3), reason: 'None, then two daemon runs');
      expect(replay.paramsOf('torrent_get').last, isNot(contains('ids')));
      expect(
        full.items.map((item) => item.id),
        unorderedEquals(delta.items.map((item) => item.id)),
      );
      await replay.finish();
    });
  });

  group('state mapping', () {
    for (final daemon in _daemons) {
      test('on ${daemon.version} tells queued, verifying, error and finished '
          'torrents apart', () async {
        final replay = _Replay(daemon, 'states');
        await replay.client.connect();
        await replay.client.execute(VerifyItems([_id(_big), _id(_album)]));

        final items = _byHash(await replay.client.poll());

        ItemState stateOf(String hash) => items[hash]!.state;
        TorrentStatus statusOf(String hash) => _extras(items[hash]!).status;
        expect(stateOf(_big), ItemState.verifying);
        expect(items[_big]!.rawState, '2 check');
        expect(statusOf(_album), TorrentStatus.queuedToVerify);
        expect(stateOf(_album), ItemState.queued);
        expect(statusOf(_queued), TorrentStatus.queuedToDownload);
        expect(stateOf(_queued), ItemState.queued);
        expect(stateOf(_single), ItemState.seeding);
        expect(stateOf(_trackerError), ItemState.error);
        expect(
          _extras(items[_trackerError]!).problem,
          TorrentProblem.trackerError,
        );
        expect(items[_trackerError]!.errorText, 'Invented tracker failure');
        expect(stateOf(_gone), ItemState.error);
        expect(_extras(items[_gone]!).problem, TorrentProblem.localError);
        expect(items[_gone]!.errorText, matches(RegExp('[Nn]o data')));
        expect(items[_single]!.errorText, isNull);
        if (daemon == _v300) {
          // 3.00 checks a ratio limit of 0 only when data moves.
          expect(stateOf(_finished), ItemState.seeding);
        } else {
          expect(statusOf(_finished), TorrentStatus.stopped);
          expect(stateOf(_finished), ItemState.finished);
          expect(stateOf(_swarm), ItemState.downloading);
          // 4.0.6 sent -1: the connected peers could not complete it then.
          expect(
            items[_swarm]!.eta,
            daemon == _v413 ? const Duration(seconds: 60) : isNull,
          );
          expect(stateOf(_missing), ItemState.queued);
        }
        await replay.finish();
      });
    }
  });

  group('details', () {
    for (final daemon in _daemons) {
      test('on ${daemon.version} lists the peers, trackers and files of a '
          'torrent', () async {
        final replay = _Replay(daemon, 'details');
        await replay.client.connect();

        final swarm = await replay.client.details(_id(_swarm));
        final album = await replay.client.details(_id(_album));

        expect(swarm.peers, isNotEmpty);
        for (final peer in swarm.peers) {
          expect(peer.address, startsWith('172.'));
          expect(peer.client, startsWith('Transmission'));
          expect(peer.isEncrypted, peer.flags.contains('E'));
          expect(peer.isIncoming, peer.flags.contains('I'));
          expect(peer.countryCode, isNull);
        }
        expect(swarm.swarmSeeders, 1);
        expect(swarm.swarmLeechers, 2);
        expect(swarm.pieceCount * swarm.pieceSize, 4194304);
        expect(swarm.creator, 'peercat-fixtures');
        expect(swarm.comment, 'Invented for Peercat tests');
        expect(swarm.createdAt, DateTime.utc(2025, 10, 20));
        expect(swarm.magnetLink, startsWith('magnet:?xt=urn:btih:$_swarm'));
        expect(
          [for (final file in album.files) (file.index, file.path)],
          [
            (0, 'Peercat Sample Album/CD1/01 Intro.flac'),
            (1, 'Peercat Sample Album/CD1/02 Outro.flac'),
            (2, 'Peercat Sample Album/cover.jpg'),
          ],
        );
        expect(
          album.files.every((file) => file.doneBytes == file.sizeBytes),
          isTrue,
        );
        expect(
          [for (final t in album.trackers) (t.tier, t.isBackup, t.host)],
          [(0, false, 'tracker'), (0, true, 'tracker'), (1, false, 'tracker')],
        );
        expect(album.trackers.first.lastAnnounceSucceeded, isTrue);
        expect(album.trackers.first.lastAnnounceResult, 'Success');
        expect(album.trackers[1].lastAnnounceSucceeded, isNull);
        expect(album.item.labels, {'music', 'invented'});
        final options = album.options;
        expect(options.downloadLimit, 900000, reason: 'kB of 1000 bytes');
        expect(options.ratioMode, SeedLimitMode.global);
        expect(options.idleLimit, const Duration(minutes: 30));
        expect(options.peerLimit, 50);
        expect(options.honorsSessionLimits, isTrue);
        expect(options.group, daemon == _v300 ? isNull : '');
        expect(options.sequentialDownload, daemon == _v413 ? isFalse : isNull);
        await replay.finish();
      });
    }
  });

  group('magnet links', () {
    for (final daemon in _daemons) {
      test('on ${daemon.version} come for many torrents in one light request, '
          'without those the daemon does not have', () async {
        final replay = _Replay(daemon, 'magnets');
        await replay.client.connect();

        final links = await replay.client.magnetLinks([
          _id(_single),
          _id(_queued),
          _id(_nowhere),
        ]);

        expect(links.keys, [_id(_single), _id(_queued)]);
        expect(
          links[_id(_queued)],
          startsWith('magnet:?xt=urn:btih:$_queued&dn=peercat-queued.bin'),
        );
        expect(replay.paramsOf('torrent_get').single['fields'], hasLength(2));
        await replay.finish();
      });
    }
  });

  group('files', () {
    for (final daemon in _daemons) {
      test(
        'on ${daemon.version} skips and prioritises chosen files only',
        () async {
          final replay = _Replay(daemon, 'files');
          final client = replay.client;
          await client.connect();

          await client.execute(
            SetFilesWanted(_id(_album), const [2], wanted: false),
          );
          await client.execute(SetFilesPriority(_id(_album), const [0], .high));
          final changed = await client.details(_id(_album));
          await client.execute(
            SetFilesWanted(_id(_album), const [2], wanted: true),
          );
          await client.execute(
            SetFilesPriority(_id(_album), const [0], .normal),
          );

          expect(
            [for (final file in changed.files) (file.wanted, file.priority)],
            [
              (true, TorrentPriority.high),
              (true, TorrentPriority.normal),
              (false, TorrentPriority.normal),
            ],
          );
          expect(replay.paramsOf('torrent_set'), [
            {
              'ids': [_album],
              daemon.name('files_unwanted', 'files-unwanted'): [2],
            },
            {
              'ids': [_album],
              daemon.name('priority_high', 'priority-high'): [0],
            },
            {
              'ids': [_album],
              daemon.name('files_wanted', 'files-wanted'): [2],
            },
            {
              'ids': [_album],
              daemon.name('priority_normal', 'priority-normal'): [0],
            },
          ]);
          await replay.finish();
        },
      );
    }
  });

  group('add', () {
    for (final daemon in _daemons) {
      test('on ${daemon.version} adds a file with its choices, a magnet link '
          'and recognises a duplicate', () async {
        final replay = _Replay(daemon, 'add');
        final client = replay.client;
        final metainfo = TorrentMetainfo.parse(_torrent('peercat-padded'));
        await client.connect();

        final padded = await client.add(
          AddTorrentFile(
            _torrent('peercat-padded'),
            unwantedFiles: const {2},
            destination: '/downloads/complete',
            startPaused: true,
            labels: const {'invented'},
          ),
        );
        final magnet = await client.add(
          AddMagnet(
            Uri.parse('magnet:?xt=urn:btih:$_nowhere&dn=Peercat%20Nowhere'),
          ),
        );
        final duplicate = await client.add(
          AddTorrentFile(_torrent('peercat-single.iso')),
        );
        final details = await client.details(_id(_padded));
        final waiting = _byHash(await client.poll())[_nowhere]!;
        await client.execute(
          RemoveItems([_id(_padded), _id(_nowhere)], deleteData: true),
        );

        expect((padded.id, padded.duplicate), (_id(_padded), false));
        expect((magnet.id, magnet.duplicate), (_id(_nowhere), false));
        expect((duplicate.id, duplicate.duplicate), (_id(_single), true));
        expect(metainfo.infoHash, _padded);
        expect(
          [for (final file in details.files) (file.index, file.path)],
          [for (final file in metainfo.files) (file.index, file.path)],
          reason: 'File indexes of the reader and the daemon agree',
        );
        expect(
          [for (final file in details.files) file.wanted],
          [true, true, false],
        );
        expect(details.item.labels, {'invented'});
        expect(waiting.name, 'Peercat Nowhere');
        expect(waiting.sizeBytes, isNull);
        expect(waiting.progress, 0);
        expect(_extras(waiting).totalBytes, isNull);
        expect(_extras(waiting).metadataProgress, 0);

        final [file, link, _] = replay.paramsOf('torrent_add');
        expect(file, {
          'metainfo': base64Encode(_torrent('peercat-padded')),
          daemon.name('files_unwanted', 'files-unwanted'): [2],
          daemon.name('download_dir', 'download-dir'): '/downloads/complete',
          'paused': true,
          if (daemon != _v300) 'labels': ['invented'],
        });
        expect(link, {
          'filename': 'magnet:?xt=urn:btih:$_nowhere&dn=Peercat%20Nowhere',
          'paused': false,
        });
        if (daemon == _v300) {
          expect(replay.paramsOf('torrent_set').single, {
            'ids': [_padded],
            'labels': ['invented'],
          });
        }
        await replay.finish();
      });
    }

    for (final daemon in _daemons) {
      test('on ${daemon.version} adds a torrent with its priority, its peer '
          'limit and at the top of its queue', () async {
        final replay = _Replay(daemon, 'add-options');
        final client = replay.client;
        await client.connect();

        await client.add(
          AddTorrentFile(
            _torrent('peercat-padded'),
            priority: .high,
            peerLimit: 40,
            queueFirst: true,
            startPaused: true,
          ),
        );
        final details = await client.details(_id(_padded));
        await client.execute(RemoveItems([_id(_padded)], deleteData: true));

        String name(String snake) =>
            daemon.name(snake, legacyName('torrent_add', snake));
        expect(
          replay.paramsOf('torrent_add').single,
          allOf(
            containsPair(name('bandwidth_priority'), 1),
            containsPair(name('peer_limit'), 40),
          ),
        );
        expect(replay.paramsOf('queue_move_top').single['ids'], [_padded]);
        expect(details.options.priority, TorrentPriority.high);
        expect(details.options.peerLimit, 40);
        expect(details.options.queuePosition, 0);
        await replay.finish();
      });
    }

    test('treats the duplicate error string of 4.0.0 to 4.0.2 as a '
        'duplicate', () async {
      // Invented from the 4.0.6 recording: those versions answer a duplicate
      // with an error string and the existing torrent.
      final recorded = FixtureAdapter.load('4.0.6/add').exchanges;
      final duplicate = recorded.firstWhere(
        (exchange) => jsonEncode(exchange['response']).contains('duplicate'),
      );
      final answer = (duplicate['response']! as Map)['body']! as Map;
      final adapter = FixtureAdapter([
        recorded[0],
        recorded[1],
        {
          'request': {
            ...duplicate['request']! as Map<String, Object?>,
            'body': {
              ...(duplicate['request']! as Map)['body']!
                  as Map<String, Object?>,
              'tag': 2,
            },
          },
          'response': {
            ...duplicate['response']! as Map<String, Object?>,
            'body': {...answer, 'result': 'duplicate torrent', 'tag': 2},
          },
        },
      ]);
      final client = TransmissionClient(
        serverId: 'server-1',
        connection: TransmissionConnection(
          addresses: [_v406.address],
          username: 'peercat',
        ),
        adapter: adapter,
      );
      await client.connect();

      final result = await client.add(
        AddTorrentFile(_torrent('peercat-single.iso')),
      );

      expect((result.id, result.duplicate), (_id(_single), true));
    });

    test('refuses links and containers without asking the daemon', () async {
      final replay = _Replay(_v413, 'connect');
      await replay.client.connect();

      await expectLater(
        replay.client.add(AddLinks([Uri.parse('https://example.com/a.zip')])),
        throwsA(
          isA<Unsupported>().having(
            (e) => e.capability,
            'capability',
            Capability.addLinks,
          ),
        ),
      );
      await expectLater(
        replay.client.add(AddContainer(Uint8List(0), ContainerType.dlc)),
        throwsA(
          isA<Unsupported>().having(
            (e) => e.capability,
            'capability',
            Capability.addContainers,
          ),
        ),
      );
      await replay.finish();
    });
  });

  group('commands', () {
    for (final daemon in _daemons) {
      test('on ${daemon.version} send the ids of the chosen torrents and the '
          "dialect's names", () async {
        final replay = _Replay(daemon, 'commands');
        await _runCommands(replay);

        expect(replay.paramsOf('torrent_start_now').single, {
          'ids': [_missing],
        });
        expect(replay.paramsOf('queue_move_top').single, {
          'ids': [_missing],
        });
        expect(replay.paramsOf('torrent_set_location').single, {
          'ids': [_single],
          'location': '/downloads/complete',
          'move': false,
        });
        expect(replay.paramsOf('torrent_rename_path'), [
          {
            'ids': [_single],
            'path': 'peercat-single.iso',
            'name': 'peercat-renamed.iso',
          },
          {
            'ids': [_single],
            'path': 'peercat-renamed.iso',
            'name': 'peercat-single.iso',
          },
          {
            'ids': [_album],
            'path': 'Peercat Sample Album/cover.jpg',
            'name': 'front.jpg',
          },
          {
            'ids': [_album],
            'path': 'Peercat Sample Album/front.jpg',
            'name': 'cover.jpg',
          },
        ]);
        expect(replay.paramsOf('session_set').first, {
          daemon.name('speed_limit_down_enabled', 'speed-limit-down-enabled'):
              true,
          daemon.name('speed_limit_down', 'speed-limit-down'): 1000,
          daemon.name('speed_limit_up_enabled', 'speed-limit-up-enabled'):
              false,
        });
        final stopAll = replay.paramsOf('torrent_stop').single['ids']! as List;
        expect(stopAll, hasLength(9));
        expect(stopAll, contains(_swarm));
      });

      test('on ${daemon.version} apply torrent options in the speed unit of '
          'the daemon', () async {
        final replay = _Replay(daemon, 'commands');
        final results = await _runCommands(replay);

        expect(replay.paramsOf('torrent_set')[1], {
          'ids': [_single],
          daemon.name('download_limited', 'downloadLimited'): true,
          daemon.name('download_limit', 'downloadLimit'): 100,
          daemon.name('seed_ratio_mode', 'seedRatioMode'): 1,
          daemon.name('seed_ratio_limit', 'seedRatioLimit'): 1.5,
          daemon.name('seed_idle_mode', 'seedIdleMode'): 2,
          daemon.name('peer_limit', 'peer-limit'): 40,
          daemon.name('bandwidth_priority', 'bandwidthPriority'): 1,
          daemon.name('honors_session_limits', 'honorsSessionLimits'): false,
        });
        final options = results.limited;
        expect(options.downloadLimited, isTrue);
        expect(options.downloadLimit, 100000);
        expect(options.ratioMode, SeedLimitMode.custom);
        expect(options.ratioLimit, 1.5);
        expect(options.idleMode, SeedLimitMode.unlimited);
        expect(options.peerLimit, 40);
        expect(options.priority, TorrentPriority.high);
        expect(options.honorsSessionLimits, isFalse);
      });

      final route = daemon == _v300 ? 'the old tracker calls' : 'the list';
      test('on ${daemon.version} edit trackers through $route', () async {
        final replay = _Replay(daemon, 'commands');
        final results = await _runCommands(replay);

        final [added, replaced, removed] = [
          for (final trackers in results.trackers)
            [for (final tracker in trackers) (tracker.tier, tracker.announce)],
        ];
        expect(added.last, (2, 'http://tracker:6969/extra/announce'));
        expect(replaced.last, (2, 'http://tracker:6969/other/announce'));
        expect(removed, added.take(3).toList());
        final edits = [
          for (final params in replay.paramsOf('torrent_set'))
            if (params.keys.any((key) => key.startsWith('tracker')))
              {...params}..remove('ids'),
        ];
        if (daemon == _v300) {
          expect(edits, [
            {
              'trackerAdd': ['http://tracker:6969/extra/announce'],
            },
            {
              'trackerReplace': [3, 'http://tracker:6969/other/announce'],
            },
            {
              'trackerRemove': [3],
            },
          ]);
        } else {
          expect(edits.last, {
            daemon.name('tracker_list', 'trackerList'):
                'http://tracker:6969/announce\n'
                'http://tracker:6969/backup/announce\n'
                '\n'
                'http://tracker:6969/second/announce',
          });
        }
      });
    }

    test(
      'refuse options a version does not have without asking the daemon',
      () async {
        final old = _Replay(_v300, 'connect');
        final middle = _Replay(_v406, 'connect');
        await old.client.connect();
        await middle.client.connect();

        await expectLater(
          old.client.execute(SetTorrentOptions([_id(_single)], group: 'slow')),
          throwsA(
            isA<Unsupported>().having(
              (e) => e.capability,
              'capability',
              Capability.bandwidthGroups,
            ),
          ),
        );
        await expectLater(
          middle.client.execute(
            SetTorrentOptions([_id(_single)], sequentialDownload: true),
          ),
          throwsA(
            isA<Unsupported>().having(
              (e) => e.capability,
              'capability',
              Capability.sequentialDownload,
            ),
          ),
        );
        await old.finish();
        await middle.finish();
      },
    );

    test('refuse the commands of file hosts through the future', () async {
      final replay = _Replay(_v413, 'connect');
      await replay.client.connect();

      await expectLater(
        replay.client.execute(ResetLinks([_id(_single)])),
        throwsA(
          isA<Unsupported>().having(
            (e) => e.capability,
            'capability',
            Capability.links,
          ),
        ),
      );
      await replay.finish();
    });
  });

  group('errors', () {
    for (final daemon in _daemons) {
      test('on ${daemon.version} report a rejected torrent with the '
          "daemon's message", () async {
        final replay = _Replay(daemon, 'errors');
        await replay.client.connect();

        await expectLater(
          replay.client.add(
            AddTorrentFile(Uint8List.fromList(utf8.encode('not a torrent'))),
          ),
          throwsA(
            isA<ServerError>().having(
              (error) => error.message,
              'message',
              daemon == _v300
                  ? 'invalid or corrupt torrent file'
                  : 'unrecognized info',
            ),
          ),
        );
        await replay.finish();
      });
    }
  });

  group('scopes', () {
    for (final daemon in _daemons) {
      test('on ${daemon.version} the front sweeps only the changing fields '
          'and rereads edited torrents, the tray asks for a few fields and '
          'matches rows by id, and details refresh only their part', () async {
        final replay = _Replay(daemon, 'scopes');
        final client = replay.client;
        await client.connect();

        final first = _byHash(await client.poll());
        await client.execute(RenameItem(_id(_single), 'peercat-renamed.iso'));
        replay.advance(const Duration(seconds: 2));
        final renamed = _byHash(await client.poll());
        replay.advance(const Duration(seconds: 30));
        await client.poll();
        replay.advance(const Duration(seconds: 30));
        await client.poll();
        await client.add(AddTorrentFile(_torrent('peercat-queued.bin')));
        replay.advance(const Duration(seconds: 20));
        final hidden = _byHash(await client.poll(scope: .hidden));
        await client.execute(RemoveItems([_id(_padded)], deleteData: false));
        replay.advance(const Duration(seconds: 50));
        final swept = _byHash(await client.poll(scope: .hidden));
        replay.advance(const Duration(seconds: 10));
        await client.poll();
        final all = await client.details(_id(_single));
        final files = await client.details(_id(_single), scope: .files);
        final trackers = await client.details(_id(_single), scope: .trackers);
        await client.details(_id(_single), scope: .peers);
        final overview = await client.details(_id(_single), scope: .overview);

        String name(String snake) =>
            daemon.name(snake, legacyName('torrent_get', snake));
        final lists = replay.paramsOf('torrent_get');
        expect(first[_single]!.name, 'peercat-single.iso');
        expect(renamed[_single]!.name, 'peercat-renamed.iso');
        expect(lists[3]['ids'], [_single]);
        expect(lists[3]['fields'], [for (final f in staticFields) name(f)]);
        expect(lists[5], isNot(contains('ids')), reason: 'the sweep');
        expect(lists[5]['fields'], [for (final f in dynamicFields) name(f)]);

        expect(lists[6], isNot(contains('ids')));
        expect(lists[6]['fields'], isNot(contains(name('hash_string'))));
        expect(lists[6]['fields'], isNot(contains(name('peers_connected'))));
        expect(lists[7]['ids'], [isA<int>()], reason: 'an unknown id');
        expect(hidden[_queued]!.name, 'peercat-queued.bin');
        expect(swept.keys, isNot(contains(_padded)));
        expect(swept.keys, containsAll([_single, _queued]));
        expect(lists[9], isNot(contains('ids')), reason: 'back in front');
        expect(lists[9]['fields'], contains(name('peers_connected')));

        int count(String method) =>
            replay.calls.where((call) => call.method == method).length;
        expect(count('session_get'), 5, reason: 'none while hidden');
        expect(count('free_space'), 4);

        expect(lists[11]['fields'], ['id', name('file_stats')]);
        expect(lists[12]['fields'], ['id', name('tracker_stats')]);
        expect(lists[13]['fields'], ['id', name('peers')]);
        expect(lists[14]['fields'], isNot(contains(name('files'))));
        expect(
          lists[14]['fields'],
          contains(name('tracker_stats')),
          reason: 'the overview counts the swarm and the next announce',
        );
        expect(files.files, hasLength(all.files.length));
        expect(trackers.trackers, hasLength(all.trackers.length));
        expect(overview.files, hasLength(all.files.length));
        expect(overview.item.name, 'peercat-renamed.iso');
        await replay.finish();
      });
    }

    for (final daemon in _daemons) {
      test('on ${daemon.version} a first list in the tray names the torrents '
          'and leaves the rest to the first list on screen', () async {
        final replay = _Replay(daemon, 'hidden-start');
        final client = replay.client;
        await client.connect();

        final hidden = _byHash(await client.poll(scope: .hidden));
        replay.advance(const Duration(seconds: 20));
        await client.poll(scope: .hidden);
        replay.advance(const Duration(seconds: 5));
        final front = _byHash(await client.poll());

        String name(String snake) =>
            daemon.name(snake, legacyName('torrent_get', snake));
        final lists = replay.paramsOf('torrent_get');
        expect(lists[0], isNot(contains('ids')));
        expect(lists[0]['fields'], containsAll([name('hash_string'), 'name']));
        expect(lists[0]['fields'], isNot(contains(name('total_size'))));
        expect(lists[0]['fields'], isNot(contains('trackers')));
        expect(hidden[_single]!.name, startsWith('peercat-'));
        expect(hidden[_single]!.name, front[_single]!.name);
        expect(lists[2], isNot(contains('ids')), reason: 'the full list');
        expect(lists[2]['fields'], contains(name('total_size')));
        expect(front[_single]!.sizeBytes, greaterThan(0));
        await replay.finish();
      });
    }

    test('a daemon that ran for less time than before was restarted behind '
        'something that hid it, and the list is read anew', () async {
      // From the 3.00 recording: the first poll, then a delta whose numbers
      // tell of a restart, and the full list read again.
      final recorded = FixtureAdapter.load('3.00/scopes').exchanges;
      final restarted =
          jsonDecode(jsonEncode(recorded[9])) as Map<String, Object?>;
      final stats =
          ((restarted['response']! as Map)['body']! as Map)['arguments']!
              as Map;
      (stats['current-stats']! as Map)['secondsActive'] = 5;
      final replay = _Replay.of(
        _v300,
        _renumbered([
          for (final index in [0, 1, 2, 3, 4, 5, 8]) recorded[index],
          restarted,
          recorded[10],
          recorded[2],
          recorded[3],
        ]),
      );
      await replay.client.connect();
      await replay.client.poll();
      replay.advance(const Duration(seconds: 2));

      final snapshot = await replay.client.poll();

      final lists = replay.paramsOf('torrent_get');
      expect(lists.last, isNot(contains('ids')));
      expect(lists.last['fields'], contains('name'));
      expect(snapshot.items, hasLength(2));
      await replay.finish();
    });
  });

  group('settings', () {
    for (final daemon in _daemons) {
      test('on ${daemon.version} reads every daemon option in bytes and '
          "weekdays, changes some in the dialect's names, tests the port "
          'and reports a blocklist that could not be fetched', () async {
        final replay = _Replay(daemon, 'settings');
        final client = replay.client;
        final info = await client.connect();

        final before = await client.settings();
        await client.execute(
          const SetDaemonOptions(
            DaemonOptions(
              downloadQueueSize: 4,
              slowSchedule: true,
              slowFrom: Duration(hours: 1),
              slowUntil: Duration(hours: 7),
              slowDays: {1, 2, 3, 4, 5},
              slowDownloadLimit: 2000000,
              encryption: .allowed,
              blocklistUrl: 'http://127.0.0.1:9/blocklist.gz',
            ),
          ),
        );
        final after = await client.settings();
        final ipv4 = await client.testPort(ipv6: false);
        final ipv6 = await client.testPort(ipv6: true);
        final update = client.execute(const UpdateBlocklist());
        await expectLater(update, throwsA(isA<ServerError>()));
        await client.execute(
          SetDaemonOptions(
            DaemonOptions(
              downloadQueueSize: before.options.downloadQueueSize,
              slowSchedule: before.options.slowSchedule,
              slowFrom: before.options.slowFrom,
              slowUntil: before.options.slowUntil,
              slowDays: before.options.slowDays,
              slowDownloadLimit: before.options.slowDownloadLimit,
              encryption: before.options.encryption,
              blocklistUrl: before.options.blocklistUrl,
            ),
          ),
        );

        expect(info.capabilities, contains(Capability.serverSettings));
        final options = before.options;
        expect(before.version, startsWith(daemon.version));
        expect(before.jsonRpc, daemon.jsonRpc);
        expect(before.configDir, '/config');
        expect(options.downloadDir, '/downloads/complete');
        expect(options.slowDownloadLimit, 50000);
        expect(options.slowFrom, const Duration(hours: 9));
        expect(options.slowUntil, const Duration(hours: 17));
        expect(options.slowDays, {1, 2, 3, 4, 5, 6, 7});
        expect(options.encryption, Encryption.preferred);
        expect(options.cacheSizeMegabytes, 4);
        expect(options.blocklistUrl, 'http://www.example.com/blocklist');
        expect(options.utp, isFalse);
        expect(options.doneScriptEnabled, isFalse);
        expect(
          options.defaultTrackers,
          daemon == _v300 ? isNull : isEmpty,
          reason: 'default trackers came with 4.0',
        );
        final set = replay.paramsOf('session_set').first;
        String name(String snake) =>
            daemon.name(snake, legacyName('session_set', snake));
        expect(set, {
          name('alt_speed_down'): 2000,
          name('alt_speed_time_enabled'): true,
          name('alt_speed_time_begin'): 60,
          name('alt_speed_time_end'): 420,
          name('alt_speed_time_day'): 62,
          name('download_queue_size'): 4,
          'encryption': daemon.jsonRpc ? 'allowed' : 'tolerated',
          name('blocklist_url'): 'http://127.0.0.1:9/blocklist.gz',
        });
        expect(after.options.slowDays, {1, 2, 3, 4, 5});
        expect(after.options.slowSchedule, isTrue);
        expect(after.options.slowDownloadLimit, 2000000);
        expect(after.options.downloadQueueSize, 4);
        expect(after.options.encryption, Encryption.allowed);
        expect(ipv4, PortCheck.closed);
        expect(ipv6, PortCheck.unknown);
        expect(
          replay.paramsOf('port_test'),
          daemon.jsonRpc
              ? [
                  {'ip_protocol': 'ipv4'},
                  {'ip_protocol': 'ipv6'},
                ]
              : [<String, Object?>{}],
          reason: 'IPv6 is asked from 4.1 on',
        );
        await replay.finish();
      });
    }
  });

  group('free space', () {
    for (final daemon in _daemons) {
      test('on ${daemon.version} tells the free space of a folder, and '
          'nothing for one that does not exist', () async {
        final replay = _Replay(daemon, 'free-space');
        await replay.client.connect();

        expect(await replay.client.freeSpaceAt('/config'), 982245580800);
        expect(await replay.client.freeSpaceAt('/nowhere/at/all'), isNull);
        await replay.finish();
      });
    }
  });

  group('kept connections', () {
    Future<_Replay> connected() async {
      final replay = _Replay(_v413, 'poll');
      await replay.client.connect();
      return replay;
    }

    for (final daemon in _daemons) {
      test('on ${daemon.version} repeat a poll once when the daemon closed '
          'the connection under it', () async {
        final replay = _Replay(daemon, 'poll');
        await replay.client.connect();
        replay.adapter.failures.add(closedConnection);

        final snapshot = await replay.client.poll();

        expect(snapshot.items, hasLength(9));
        expect(replay.adapter.failures, isEmpty);
      });
    }

    test('never repeat a command, which the daemon may have carried out '
        'before the connection closed', () async {
      final replay = await connected();
      await replay.client.poll();
      final sent = replay.adapter.requests.length;
      replay.adapter.failures.add(closedConnection);

      await expectLater(
        replay.client.execute(StopItems([_id(_album)])),
        throwsA(isA<Unreachable>()),
      );
      expect(replay.adapter.requests, hasLength(sent));
    });

    test('report Unreachable when the repeated poll finds its connection '
        'closed too', () async {
      final replay = await connected();
      replay.adapter.failures.addAll([closedConnection, closedConnection]);

      await expectLater(replay.client.poll(), throwsA(isA<Unreachable>()));
      expect(replay.adapter.failures, isEmpty);
      expect(replay.adapter.requests, hasLength(2), reason: 'connect only');
    });

    test('stay open for 40 s, above the 30 s between polls in the tray and '
        'below the 50 s after which the daemon closes them', () async {
      final client = TransmissionClient(
        serverId: 'server-1',
        connection: TransmissionConnection(addresses: [_v413.address]),
      );
      addTearDown(client.close);

      final clients = await runOffline(
        () => expectLater(client.connect(), throwsA(isA<Unreachable>())),
      );

      expect(
        [for (final http in clients) http.idleTimeout],
        [const Duration(seconds: 40)],
      );
    });

    test('do not repeat a poll the daemon did not answer in time', () async {
      final replay = await connected();
      replay.adapter.failures.add(
        (options) => DioException.receiveTimeout(
          timeout: options.receiveTimeout!,
          requestOptions: options,
        ),
      );

      await expectLater(replay.client.poll(), throwsA(isA<TimedOut>()));
      expect(replay.adapter.requests, hasLength(2), reason: 'connect only');
    });
  });

  test('every recorded change names its torrents explicitly', () {
    const mutating = {
      'torrent_start',
      'torrent_start_now',
      'torrent_stop',
      'torrent_verify',
      'torrent_reannounce',
      'torrent_remove',
      'torrent_set',
      'torrent_set_location',
      'torrent_rename_path',
      'queue_move_top',
      'queue_move_up',
      'queue_move_down',
      'queue_move_bottom',
    };
    var changes = 0;
    for (final file
        in Directory('test/fixtures/transmission')
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.json'))) {
      final exchanges = (jsonDecode(file.readAsStringSync()) as List)
          .cast<Map<String, Object?>>();
      for (final exchange in exchanges) {
        final body = (exchange['request']! as Map<String, Object?>)['body'];
        for (final call
            in (body is List ? body : [body]).cast<Map<String, Object?>>()) {
          final method = '${call['method']}'.replaceAll('-', '_');
          if (!mutating.contains(method)) continue;
          changes++;
          final params = (call['params'] ?? call['arguments'])! as Map;
          expect(
            params['ids'],
            isA<List<Object?>>().having((ids) => ids, 'ids', isNotEmpty),
            reason: '$method in ${file.path}',
          );
        }
      }
    }
    expect(changes, greaterThan(50));
  });
}
