import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';
import 'package:peercat/features/servers/connection_test.dart';

import '../../../clients/jdownloader/support/direct_network.dart';
import '../../../clients/jdownloader/support/fake_my_jdownloader.dart';

/// The core revision the device reports, as a recorded JDownloader did.
const coreRevision = '50639';

final String _appKey = clientIdentifier(version: '1.0.0', os: 'android');

/// Signs in to a fake My.JDownloader account and prepares the connection
/// test of its device.
///
/// [offered] the addresses the device offers for a direct connection.
/// [reachable] the origins among them that answer, such as
/// `http://192.168.1.30:3128`.
/// [held] makes the requests to an origin wait until its future completes.
/// [offline] whether the device is not connected to My.JDownloader.
/// [preferDirect] whether the device is called directly when it can be.
Future<ConnectionTest> deviceLadder({
  List<(String, int)> offered = const [],
  Set<String> reachable = const {},
  Map<String, Future<void>> held = const {},
  bool offline = false,
  bool preferDirect = true,
}) async {
  final server = FakeMyJDownloader(
    email: 'cat@example.org',
    password: 'claws',
    device: (path, _) => switch (path) {
      '/device/ping' when offline => throw FakeDeviceError(504, 'OFFLINE'),
      '/device/ping' => true,
      '/device/getDirectConnectionInfos' => {
        'mode': offered.isEmpty ? 'NONE' : 'LAN_WAN_MANUAL',
        'infos': [
          for (final (ip, port) in offered) {'ip': ip, 'port': port},
        ],
        'rebindProtectionDetected': false,
      },
      '/jd/version' => 48637,
      '/jd/getCoreRevision' => int.parse(coreRevision),
      '/config/get' => '/output',
      _ => throw FakeDeviceError(404, 'API_COMMAND_NOT_FOUND'),
    },
  );
  final signIn = await MyJDownloaderSession.signIn(
    email: 'cat@example.org',
    password: 'claws',
    appKey: _appKey,
    relay: server.http(),
  );
  return ConnectionTest.myJDownloader(
    session: MyJDownloaderSession(
      signIn.secrets,
      appKey: _appKey,
      relay: server.http(),
    ),
    device: signIn.devices.single,
    preferDirect: preferDirect,
    directHttp: (address) => ServerHttp(baseUri: address)
      ..dio.httpClientAdapter = _Held(
        DirectNetwork(server, reachable: () => reachable),
        held,
      ),
  );
}

final class _Held implements HttpClientAdapter {
  new(this._network, this._held);

  final HttpClientAdapter _network;
  final Map<String, Future<void>> _held;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await _held[options.uri.origin];
    return await _network.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}
