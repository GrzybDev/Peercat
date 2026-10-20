import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/server.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

ServerProfile _server(String id, String name, String host) => ServerProfile(
  id: id,
  name: name,
  connection: TransmissionConnection(
    addresses: [Uri.parse('http://$host:9091/transmission/rpc')],
  ),
);

void main() {
  testWidgets('mappings are added, changed and removed per server, and a '
      'server on this computer needs none', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pumpPeercat(
      tester,
      profiles: [
        _server('nas', 'NAS', '192.168.1.20').copyWith(
          pathMappings: const [
            PathMapping(remote: '/mnt/data', local: r'\\NAS\data'),
          ],
        ),
        _server('seedbox', 'Seedbox', 'seedbox.example'),
        _server('here', 'Here', '127.0.0.1'),
      ],
      factory: FakeClientFactory({
        'nas': FakeClient(),
        'seedbox': FakeClient(serverId: 'seedbox'),
        'here': FakeClient(serverId: 'here'),
      }),
    );
    container.read(routerProvider).go('/settings/computer');
    await tester.pumpAndSettle();

    expect(find.text(r'\\NAS\data'), findsOneWidget);
    expect(find.text('not mapped'), findsOneWidget, reason: 'Seedbox');
    expect(find.text('same disk'), findsOneWidget, reason: 'Here');

    await tester.tap(find.text('Add mapping'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Seedbox'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Folder on the server'),
      '/home/seed',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'The same folder on this computer'),
      r'S:\seed',
    );
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.tap(find.text(r'\\NAS\data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    final profiles = {
      for (final profile in container.read(profilesProvider))
        profile.id: profile.pathMappings,
    };
    expect(profiles, {
      'nas': isEmpty,
      'seedbox': [const PathMapping(remote: '/home/seed', local: r'S:\seed')],
      'here': isEmpty,
    });
    debugDefaultTargetPlatformOverride = null;
  });
}
