import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_local_transport.dart';
import 'package:peercat/clients/jdownloader/jdownloader_transport.dart';

import 'support/recorded_api.dart';

void main() {
  late ReplayAdapter jd;
  late JdLocalTransport api;

  setUp(() {
    jd = ReplayAdapter.scenario('local_transport');
    api = JdLocalTransport(
      ServerHttp(baseUri: Uri.parse('http://127.0.0.1:3128'))
        ..dio.httpClientAdapter = jd,
    );
  });

  test(
    'sends the parameters as plain JSON values and returns the data',
    () async {
      final folder = await api.call('/config/get', [
        'org.jdownloader.settings.GeneralSettings',
        null,
        'DefaultDownloadFolder',
      ]);

      expect(folder, '/output');
      expect(jd.unexpected, isEmpty);
    },
  );

  test('repeats a read once when JDownloader closed the connection under '
      'it', () async {
    jd.closedConnections = 1;

    expect(await api.call('/jd/version', const []), isNotNull);
    expect(jd.closedConnections, 0);
    expect(jd.calls, hasLength(1));
  });

  test('never repeats a change, which JDownloader may have carried out '
      'before the connection closed', () async {
    jd.closedConnections = 1;

    await expectLater(
      api.call('/downloadcontroller/start', const []),
      throwsA(isA<Unreachable>()),
    );
    expect(jd.calls, isEmpty);
  });

  test('reports an error by the type JDownloader gives it', () async {
    await expectLater(
      api.call('/events/listen', [1]),
      throwsA(isA<JdError>().having((e) => e.type, 'type', 'FILE_NOT_FOUND')),
    );
  });

  test(
    'reports a method JDownloader does not know as a server error',
    () async {
      await expectLater(
        api.call('/peercat/missing', const []),
        throwsA(isA<ServerError>()),
      );
    },
  );

  test(
    'reports a proxy that refuses the credentials as unauthorized',
    () async {
      final proxy = JdLocalTransport(
        ServerHttp(baseUri: Uri.parse('https://jd.example.org'))
          ..dio.httpClientAdapter = ReplayAdapter([
            Exchange(
              path: '/jd/version',
              params: const [],
              status: 401,
              body: '<html>401 Authorization Required</html>',
            ),
          ]),
      );

      await expectLater(
        proxy.call('/jd/version', const []),
        throwsA(isA<Unauthorized>()),
      );
    },
  );
}
