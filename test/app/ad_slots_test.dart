import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat_ads/peercat_ads.dart';

import '../features/sessions/fake_client.dart';
import '../support/app_harness.dart';

void main() {
  for (final (name, size) in [
    ('phone', const Size(412, 892)),
    // Wide enough for the test font's broad figures in the speed card.
    ('desktop', const Size(1600, 900)),
  ]) {
    testWidgets('the FOSS build leaves the places for ads on the $name '
        'dashboard, statistics and settings empty', (tester) async {
      tester.view
        ..physicalSize = size * 3
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final clients = {
        for (final id in ['nas', 'seedbox'])
          id: FakeClient(serverId: id)
            ..results.add(const Snapshot(items: [], stats: ServerStats())),
      };
      final container = await pumpPeercat(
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
      final router = container.read(routerProvider);

      for (final (route, place) in [
        ('/', find.byType(AdSlot)),
        ('/stats', find.byType(AdSlot)),
        if (name == 'phone') ...[
          ('/stats/servers', find.byType(AdSlot)),
          ('/settings', find.byType(AdSettings)),
        ] else
          ('/settings/about', find.byType(AdSettings)),
      ]) {
        router.go(route);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          place,
          500,
          scrollable: find.byType(Scrollable).last,
        );

        expect(place, findsOneWidget, reason: route);
        expect(tester.getSize(place).height, 0, reason: route);
      }
    });
  }
}
