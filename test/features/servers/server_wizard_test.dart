import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/lan_search.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/client_factory.dart';

import '../../support/app_harness.dart';

// The session of a saved server stays connecting, as the test ends there.
final class _Unconnected implements ClientFactory {
  @override
  Future<DownloadClient> create(
    ServerProfile profile, {
    String? password,
    RouteListener? onRoute,
  }) => Completer<DownloadClient>().future;
}

void main() {
  testWidgets('a server saved from the local API form stays a JDownloader '
      'server', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    final server = (await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    addTearDown(server.close);
    server.listen((request) async {
      request.response.write(jsonEncode({'data': 1}));
      await request.response.close();
    });
    final container = await pumpPeercat(tester, factory: _Unconnected());
    container
        .read(routerProvider)
        .go(
          '/servers/new',
          extra: FoundServer(
            kind: .jdownloader,
            address: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
        );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'Workshop');
    await tester.pump();
    await tester.tap(find.text('Test the connection'));
    for (
      var i = 0;
      i < 100 && find.text('Save the server').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.tap(find.text('Save the server'));
    await tester.pump();

    expect(
      container.read(profilesProvider).single.connection,
      isA<JDownloaderLocalConnection>(),
    );
    await tester.pumpWidget(const SizedBox());
  });
}
