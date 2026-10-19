import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/transmission/transmission_client.dart';
import 'package:peercat/domain/server.dart';

import 'fixture_adapter.dart';

// The fixtures were recorded from linuxserver/transmission 3.00, 4.0.6 and
// 4.1.3 in Docker, seeding and downloading invented torrents among
// themselves through a local tracker.
final class _Daemon {
  const new(this.version, this.port, {required this.jsonRpc});

  final String version;
  final int port;
  final bool jsonRpc;

  Uri get address => Uri.parse('http://127.0.0.1:$port/transmission/rpc');
}

const _v300 = _Daemon('3.00', 19091, jsonRpc: false);
const _v406 = _Daemon('4.0.6', 19092, jsonRpc: false);
const _v413 = _Daemon('4.1.3', 19093, jsonRpc: true);
const List<_Daemon> _daemons = [_v300, _v406, _v413];

/// A client replaying one recorded scenario.
final class _Replay {
  new(this.daemon, String scenario, {String? password, List<Uri>? addresses})
    : adapter = FixtureAdapter.load('${daemon.version}/$scenario') {
    client = TransmissionClient(
      serverId: 'server-1',
      connection: TransmissionConnection(
        addresses: addresses ?? [daemon.address],
        username: 'peercat',
      ),
      password: password,
      adapter: adapter,
      clock: () => now,
    );
  }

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
    test('on 4.1 asks for the list and the numbers in one batch', () async {
      final replay = _Replay(_v413, 'poll');
      await replay.client.connect();

      await replay.client.poll();

      final [_, _, batch, freeSpace] = replay.adapter.requests;
      expect(
        [for (final call in batch! as List) (call as Map)['method']],
        ['torrent_get', 'session_stats', 'session_get'],
      );
      expect(freeSpace, containsPair('method', 'free_space'));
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
}
