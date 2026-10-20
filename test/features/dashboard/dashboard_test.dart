import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/domain/server.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

void main() {
  testWidgets('a server that stops answering gets a banner at the top of the '
      'dashboard, with a way to try again at once', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final nas = FakeClient()
      ..results.addAll([
        Snapshot(
          items: [torrent('a', name: 'Alpha')],
          stats: const ServerStats(),
        ),
        const TimedOut(),
      ]);
    final seedbox = FakeClient(serverId: 'seedbox')
      ..results.add(
        Snapshot(
          items: [
            for (final name in ['Bravo', 'Charlie', 'Delta'])
              torrent(name, serverId: 'seedbox', downloadRate: 1000000),
          ],
          stats: const ServerStats(),
        ),
      );
    await pumpPeercat(
      tester,
      profiles: [
        for (final id in ['nas', 'seedbox'])
          ServerProfile(
            id: id,
            name: id == 'nas' ? 'NAS' : 'Seedbox',
            connection: TransmissionConnection(
              addresses: [
                Uri.parse('http://$id.example:9091/transmission/rpc'),
              ],
            ),
          ),
      ],
      factory: FakeClientFactory({'nas': nas, 'seedbox': seedbox}),
    );
    await tester.pumpAndSettle();
    expect(find.text('NAS does not answer'), findsNothing);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(find.text('NAS does not answer'), findsOneWidget);
    await tester.tap(find.text('Try now'));
    await tester.pumpAndSettle();
    expect(nas.calls.where((call) => call == 'connect'), hasLength(2));
  });

  for (final (width, label) in [(412.0, '2/2'), (700.0, '2 of 2 connected')]) {
    testWidgets('the bar says how many servers are connected in full when it '
        'fits, and as a count when not ($width dp)', (tester) async {
      tester.view
        ..physicalSize = Size(width, 892) * 3
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final clients = {
        for (final id in ['nas', 'seedbox'])
          id: FakeClient(serverId: id)
            ..results.add(const Snapshot(items: [], stats: ServerStats())),
      };
      await pumpPeercat(
        tester,
        profiles: [
          for (final id in clients.keys)
            ServerProfile(
              id: id,
              name: id,
              connection: TransmissionConnection(
                addresses: [
                  Uri.parse('http://$id.example:9091/transmission/rpc'),
                ],
              ),
            ),
        ],
        factory: FakeClientFactory(clients),
      );
      await tester.pumpAndSettle();

      expect(find.text(label), findsOneWidget);
    });
  }
}
