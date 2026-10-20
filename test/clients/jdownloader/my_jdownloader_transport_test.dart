import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_transport.dart';

import '../http/connection_failures.dart';
import 'support/fake_my_jdownloader.dart';

final String _appKey = myJDownloaderAppKey(version: '1.0.0', os: 'windows');

void main() {
  late FakeMyJDownloader server;
  late MyJDownloaderSession session;
  late Set<String> reachable;
  late Set<String> slow;
  late List<String> broken;

  setUp(() async {
    server = FakeMyJDownloader(
      email: 'cat@example.org',
      password: 'claws',
      device: (path, params) => switch (path) {
        '/device/getDirectConnectionInfos' => {
          'mode': 'LAN',
          'infos': [
            {'ip': '10.9.9.9', 'port': 3129},
            {'ip': '192.168.1.10', 'port': 41234},
            {'ip': '[fd00::10]', 'port': 41234},
          ],
          'rebindProtectionDetected': false,
        },
        '/device/ping' => true,
        _ => 48637,
      },
    );
    final signIn = await MyJDownloaderSession.signIn(
      email: 'cat@example.org',
      password: 'claws',
      appKey: _appKey,
      relay: server.http(),
    );
    session = MyJDownloaderSession(
      signIn.secrets,
      appKey: _appKey,
      relay: server.http(),
    );
    reachable = {'http://192.168.1.10:41234'};
    slow = {};
    broken = [];
  });

  MyJDownloaderTransport transport({bool preferDirect = true}) =>
      MyJDownloaderTransport(
        session,
        server.deviceId,
        preferDirect: preferDirect,
        directHttp: (address) => ServerHttp(baseUri: address)
          ..dio.httpClientAdapter = _Network(
            server,
            () => reachable,
            () => slow,
            () => broken,
          ),
      );

  test('calls the device directly at the address that answers', () async {
    final jd = transport();

    expect(await jd.call('/jd/version', const []), 48637);

    expect(jd.route, 'http://192.168.1.10:41234');
    expect(jd.reachesDevice, isTrue);
    expect(server.calls.last, endsWith('/jd/version'));
    expect(server.origins.last, 'http://192.168.1.10:41234');
  });

  test('tries https when the device refuses plain http', () async {
    reachable = {'https://192.168.1.10:41234'};
    final jd = transport();

    await jd.call('/jd/version', const []);

    expect(jd.route, 'https://192.168.1.10:41234');
  });

  test(
    'falls back to the relay when the device stops answering directly',
    () async {
      final jd = transport();
      await jd.call('/jd/version', const []);
      reachable = {};
      server.origins.clear();

      expect(await jd.call('/jd/version', const []), 48637);

      expect(jd.route, 'https://api.jdownloader.org');
      expect(jd.reachesDevice, isFalse);
      expect(server.origins, ['https://api.jdownloader.org']);
    },
  );

  test('repeats a read directly when the device closed the connection under '
      'it, keeping the direct route', () async {
    final jd = transport();
    await jd.call('/jd/version', const []);
    broken = ['http://192.168.1.10:41234'];
    server.origins.clear();

    expect(await jd.call('/downloadsV2/queryLinks', const []), 48637);

    expect(broken, isEmpty);
    expect(server.origins, ['http://192.168.1.10:41234']);
    expect(jd.reachesDevice, isTrue);
  });

  test('repeats a read through the relay when the direct connection broke '
      'under the repeat too', () async {
    final jd = transport();
    await jd.call('/jd/version', const []);
    broken = ['http://192.168.1.10:41234', 'http://192.168.1.10:41234'];
    server.origins.clear();

    expect(await jd.call('/downloadsV2/queryLinks', const []), 48637);

    expect(broken, isEmpty);
    expect(server.origins, ['https://api.jdownloader.org']);
    expect(jd.reachesDevice, isFalse);
  });

  test('sends a change through the relay when no direct connection could be '
      'opened, as nothing reached the device', () async {
    final jd = transport();
    await jd.call('/jd/version', const []);
    reachable = {};
    server.origins.clear();

    expect(await jd.call('/downloadsV2/forceDownload', const []), 48637);

    expect(server.calls.last, endsWith('/downloadsV2/forceDownload'));
    expect(server.origins, ['https://api.jdownloader.org']);
    expect(jd.reachesDevice, isFalse);
  });

  test('does not repeat through the relay a change whose direct connection '
      'broke under it, as the device may have carried it out', () async {
    final jd = transport();
    await jd.call('/jd/version', const []);
    broken = ['http://192.168.1.10:41234'];
    server.origins.clear();

    await expectLater(
      jd.call('/downloadsV2/forceDownload', const []),
      throwsA(isA<Unreachable>()),
    );

    expect(broken, isEmpty);
    expect(server.origins, isEmpty);
    expect(jd.reachesDevice, isFalse);
  });

  test('does not repeat through the relay a call the device did not answer '
      'in time, as the device may have carried it out', () async {
    final jd = transport();
    await jd.call('/jd/version', const []);
    slow = {'http://192.168.1.10:41234'};
    server.origins.clear();

    await expectLater(
      jd.call('/downloadsV2/forceDownload', const []),
      throwsA(isA<TimedOut>()),
    );

    expect(server.origins, isEmpty);
    expect(jd.reachesDevice, isFalse);
  });

  test('stays on the relay when no address answers', () async {
    reachable = {};
    final jd = transport();

    expect(await jd.call('/jd/version', const []), 48637);
    await jd.call('/jd/version', const []);

    expect(jd.route, 'https://api.jdownloader.org');
    expect(
      server.calls.where((path) => path.endsWith('/getDirectConnectionInfos')),
      hasLength(1),
      reason: 'the next search waits a few minutes',
    );
  });

  test('reports what every offered address gave, keeping the route', () async {
    slow = {'http://10.9.9.9:3129', 'https://10.9.9.9:3129'};
    reachable = {...reachable, ...slow};
    final jd = transport(preferDirect: false);

    final report = await jd.checkDirect();

    expect(report.mode, 'LAN');
    expect(
      {
        for (final check in report.addresses)
          '${check.host}:${check.port}': (
            check.reached?.toString(),
            check.failure.runtimeType,
          ),
      },
      {
        '10.9.9.9:3129': (null, TimedOut),
        '192.168.1.10:41234': ('http://192.168.1.10:41234', Null),
        'fd00::10:41234': (null, Unreachable),
      },
    );
    expect(jd.route, 'https://api.jdownloader.org');
  });

  test('keeps a direct connection open for 70 s, above the minute between '
      'polls in the tray', () async {
    final jd = MyJDownloaderTransport(
      session,
      server.deviceId,
      preferDirect: true,
    );
    addTearDown(jd.close);

    final clients = await runOffline(() => jd.call('/jd/version', const []));

    expect(
      {for (final http in clients) http.idleTimeout},
      {const Duration(seconds: 70)},
    );
  });

  test('never looks for the device when direct connections are off', () async {
    final jd = transport(preferDirect: false);

    await jd.call('/jd/version', const []);

    expect(
      server.calls,
      isNot(contains(endsWith('/getDirectConnectionInfos'))),
    );
    expect(jd.route, 'https://api.jdownloader.org');
  });
}

/// Passes requests to the device only at the origins currently reachable,
/// lets those that are slow time out, and closes the connection under one
/// request to a broken origin for each time it is listed.
final class _Network implements HttpClientAdapter {
  new(this._device, this._reachable, this._slow, this._broken);

  final HttpClientAdapter _device;
  final Set<String> Function() _reachable;
  final Set<String> Function() _slow;
  final List<String> Function() _broken;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (!_reachable().contains(options.uri.origin)) {
      throw refusedConnection(options);
    }
    if (_slow().contains(options.uri.origin)) {
      throw DioException.receiveTimeout(
        timeout: options.receiveTimeout!,
        requestOptions: options,
      );
    }
    if (_broken().remove(options.uri.origin)) throw closedConnection(options);
    return _device.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}
