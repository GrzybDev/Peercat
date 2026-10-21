import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/features/sessions/client_factory.dart';

void main() {
  test('the identifier names Peercat, its version and the system', () {
    expect(
      [
        for (final os in ['windows', 'linux', 'android'])
          clientIdentifier(version: '1.2.3', os: os),
      ],
      [
        'Peercat/1.2.3 (Windows)',
        'Peercat/1.2.3 (Linux)',
        'Peercat/1.2.3 (Android)',
      ],
    );
  });

  test("this build's identifier carries the version from pubspec.yaml", () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version: ([^+\s]+)',
      multiLine: true,
    ).firstMatch(pubspec)![1];

    expect(
      peercatIdentifier,
      clientIdentifier(version: version!, os: Platform.operatingSystem),
    );
    // JDownloader treats its web interface's keys differently.
    expect(peercatIdentifier, isNot(startsWith('myjd_webinterface')));
  });

  test(
    'a request to a server sends the identifier as its user agent',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      final agents = <String?>[];
      server.listen((request) {
        agents.add(request.headers.value(HttpHeaders.userAgentHeader));
        unawaited(request.response.close());
      });

      await HttpOverrides.runWithHttpOverrides(() async {
        final http = ServerHttp(
          baseUri: Uri.parse('http://127.0.0.1:${server.port}/'),
        );
        await http.dio.get<void>('/');
        http.dio.close(force: true);
      }, IdentifiedHttp('Peercat/1.2.3 (Windows)'));

      expect(agents, ['Peercat/1.2.3 (Windows)']);
    },
  );
}
