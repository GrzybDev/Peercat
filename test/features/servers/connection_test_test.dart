import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/servers/connection_test.dart';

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
}
