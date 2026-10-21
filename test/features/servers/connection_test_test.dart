import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/servers/connection_test.dart';

import 'support/device_ladder.dart';

const _info = ServerInfo(
  kind: ClientKind.transmission,
  version: '4.1.3',
  capabilities: {Capability.startStop},
);

void main() {
  late ServerSocket server;

  setUp(() async {
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((socket) => socket.destroy());
  });

  tearDown(() => server.close());

  Map<ProbeStep, ProbeStatus> statuses(ConnectionTest test) => {
    for (final MapEntry(:key, :value) in test.results.entries)
      key: value.status,
  };

  test('passes every step to a reachable server and skips TLS for plain '
      'HTTP', () async {
    final test = ConnectionTest(
      address: Uri.parse('http://127.0.0.1:${server.port}/transmission/rpc'),
      connect: (_) async => _info,
    );

    await test.run();

    expect(statuses(test), {
      ProbeStep.dns: ProbeStatus.passed,
      ProbeStep.connection: ProbeStatus.passed,
      ProbeStep.tls: ProbeStatus.skipped,
      ProbeStep.login: ProbeStatus.passed,
      ProbeStep.version: ProbeStatus.passed,
    });
    expect(test.passed, isTrue);
    expect(test.info, _info);
  });

  test('names the step where the way breaks: a closed port, refused '
      'credentials, a server that is not Transmission', () async {
    final port = server.port;
    await server.close();
    final closed = ConnectionTest(
      address: Uri.parse('http://127.0.0.1:$port/transmission/rpc'),
      connect: (_) async => _info,
    );
    await closed.run();
    expect(statuses(closed)[ProbeStep.dns], ProbeStatus.passed);
    expect(statuses(closed)[ProbeStep.connection], ProbeStatus.failed);
    expect(statuses(closed)[ProbeStep.login], ProbeStatus.pending);

    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((socket) => socket.destroy());
    final address = Uri.parse('http://127.0.0.1:${server.port}/');
    final refused = ConnectionTest(
      address: address,
      connect: (_) async => throw const Unauthorized(),
    );
    await refused.run();
    expect(statuses(refused)[ProbeStep.login], ProbeStatus.failed);
    expect(refused.results[ProbeStep.login]!.failure, isA<Unauthorized>());

    final foreign = ConnectionTest(
      address: address,
      connect: (_) async => throw const ProtocolError('Not RPC'),
    );
    await foreign.run();
    expect(statuses(foreign)[ProbeStep.login], ProbeStatus.passed);
    expect(statuses(foreign)[ProbeStep.version], ProbeStatus.failed);
  });

  test('reports a host name that does not exist at the DNS step', () async {
    final test = ConnectionTest(
      address: Uri.parse('http://peercat-nowhere.invalid:9091/'),
      connect: (_) async => _info,
    );

    await test.run();

    expect(statuses(test)[ProbeStep.dns], ProbeStatus.failed);
    expect(statuses(test)[ProbeStep.connection], ProbeStatus.pending);
  });

  group('a device of a My.JDownloader account', () {
    Future<void> until(ConnectionTest test, bool Function() reached) {
      final done = Completer<void>();
      void check() {
        if (reached() && !done.isCompleted) done.complete();
      }

      test.addListener(check);
      check();
      return done.future.whenComplete(() => test.removeListener(check));
    }

    test('signs in, reaches the device, and reads the version while the '
        'direct connection check still waits on an address', () async {
      final slowAddress = Completer<void>();
      final test = await deviceLadder(
        offered: [('192.168.1.30', 3128), ('10.8.0.4', 3128)],
        reachable: {'http://192.168.1.30:3128'},
        held: {'http://10.8.0.4:3128': slowAddress.future},
      );
      addTearDown(test.dispose);

      final run = test.run();
      await until(test, () => test.passed);

      expect(test.steps, [
        ProbeStep.account,
        ProbeStep.device,
        ProbeStep.direct,
        ProbeStep.version,
      ]);
      expect(statuses(test), {
        ProbeStep.account: ProbeStatus.passed,
        ProbeStep.device: ProbeStatus.passed,
        ProbeStep.direct: ProbeStatus.running,
        ProbeStep.version: ProbeStatus.passed,
      });
      expect(test.info!.version, coreRevision);
      expect(test.info!.route, 'http://192.168.1.30:3128');

      slowAddress.complete();
      await run;

      expect(statuses(test)[ProbeStep.direct], ProbeStatus.passed);
      expect(
        {
          for (final check in test.results[ProbeStep.direct]!.direct!.addresses)
            check.host: check.reached?.toString(),
        },
        {'192.168.1.30': 'http://192.168.1.30:3128', '10.8.0.4': null},
      );
    });

    test('leaves the direct connection out when calls always go through '
        'My.JDownloader', () async {
      final test = await deviceLadder(
        offered: [('192.168.1.30', 3128)],
        reachable: {'http://192.168.1.30:3128'},
        preferDirect: false,
      );
      addTearDown(test.dispose);

      await test.run();

      expect(statuses(test)[ProbeStep.direct], ProbeStatus.skipped);
      expect(statuses(test)[ProbeStep.version], ProbeStatus.passed);
      expect(test.info!.route, 'https://api.jdownloader.org');
    });

    test('stops at the device step when JDownloader is not connected to '
        'My.JDownloader', () async {
      final test = await deviceLadder(offline: true);
      addTearDown(test.dispose);

      await test.run();

      expect(statuses(test), {
        ProbeStep.account: ProbeStatus.passed,
        ProbeStep.device: ProbeStatus.failed,
        ProbeStep.direct: ProbeStatus.pending,
        ProbeStep.version: ProbeStatus.pending,
      });
      expect(test.results[ProbeStep.device]!.failure, isA<Unreachable>());
      expect(test.stopped, isTrue);
    });
  });
}
