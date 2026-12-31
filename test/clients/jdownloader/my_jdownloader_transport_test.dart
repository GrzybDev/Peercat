import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_client.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_transport.dart';

import '../http/connection_failures.dart';
import 'support/direct_network.dart';
import 'support/fake_my_jdownloader.dart';

final String _appKey = clientIdentifier(version: '1.0.0', os: 'windows');

void main() {
  late FakeMyJDownloader server;
  late MyJDownloaderSession session;
  late MyJDownloaderDevice device;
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
    device = signIn.devices.single;
    session = MyJDownloaderSession(
      signIn.secrets,
      appKey: _appKey,
      relay: server.http(),
    );
    reachable = {'http://192.168.1.10:41234'};
    slow = {};
    broken = [];
  });

  MyJDownloaderTransport transport({
    bool preferDirect = true,
    String? knownId,
    bool uniqueName = true,
  }) => MyJDownloaderTransport(
    session,
    MyJDownloaderDevice(
      id: knownId ?? device.id,
      name: device.name,
      type: device.type,
    ),
    preferDirect: preferDirect,
    uniqueName: uniqueName,
    directHttp: (address) => ServerHttp(baseUri: address)
      ..dio.httpClientAdapter = DirectNetwork(
        server,
        reachable: () => reachable,
        slow: () => slow,
        broken: () => broken,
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
    expect(
      [for (final check in report.addresses) check.took != null],
      [false, true, false],
      reason: 'only an address that answered took a time',
    );
    expect(jd.route, 'https://api.jdownloader.org');
  });

  test('keeps a direct connection open for 70 s, above the minute between '
      'polls in the tray', () async {
    final jd = MyJDownloaderTransport(session, device, preferDirect: true);
    addTearDown(jd.close);

    final clients = await runOffline(() => jd.call('/jd/version', const []));

    expect(
      {for (final http in clients) http.idleTimeout},
      {const Duration(seconds: 70)},
    );
  });

  test('connects to a device that got a new id, as JDownloader does when its '
      'Docker container is recreated', () async {
    final jd = transport(knownId: 'the-id-before-the-update');

    final info = await JDownloaderClient('nas', jd).connect();

    expect(info.version, '48637');
    expect(info.route, 'http://192.168.1.10:41234');
  });

  test('never takes another JDownloader of the same name for a device that is '
      'gone, as two computers of one user have', () async {
    final gone = throwsA(isA<Unreachable>());

    await expectLater(
      transport(knownId: 'gone', uniqueName: false).open(),
      gone,
      reason: 'it may be the device of the other server of that name',
    );
    server.namesakes.add('laptop');
    await expectLater(
      transport(knownId: 'gone').open(),
      gone,
      reason: 'nothing tells which of the two it would be',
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
