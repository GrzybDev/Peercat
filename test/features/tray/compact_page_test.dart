import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

void main() {
  testWidgets('the compact window shows speeds and what is active, and '
      'pauses every server that can', (tester) async {
    tester.view
      ..physicalSize = const Size(380, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client =
        FakeClient(
            capabilities: const {
              Capability.startStop,
              Capability.globalStartStop,
              Capability.alternativeSpeed,
            },
          )
          ..results.add(
            Snapshot(
              items: [
                torrent('a', name: 'Alpha', downloadRate: 2000000),
                torrent('b', name: 'Bravo', state: .stopped),
              ],
              stats: const ServerStats(
                downloadRate: 2000000,
                alternativeSpeed: false,
              ),
            ),
          );
    final container = await pumpPeercat(
      tester,
      profiles: [
        ServerProfile(
          id: 'nas',
          name: 'NAS',
          connection: TransmissionConnection(
            addresses: [Uri.parse('http://192.168.1.20:9091/transmission/rpc')],
          ),
        ),
      ],
      factory: FakeClientFactory({'nas': client}),
    );
    // The start page, which the compact window never shows, does not fit 380
    // pixels in the test font.
    tester.takeException();
    container.read(routerProvider).go('/tray');
    await tester.pumpAndSettle();

    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Bravo'), findsNothing, reason: 'it is stopped');
    expect(tester.takeException(), isNull, reason: 'it fits');

    await tester.tap(find.text('Pause all'));
    await tester.tap(find.text('Slow mode'));
    await tester.pumpAndSettle();

    expect(client.commands, [
      isA<ControlDownloads>().having(
        (c) => c.control,
        'control',
        DownloadsControl.stop,
      ),
      isA<SetAlternativeSpeed>().having((c) => c.enabled, 'enabled', true),
    ]);
  });
}
