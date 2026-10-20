import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/intake_item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/intake/intake_provider.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

final List<ServerProfile> _servers = [
  for (final (id, name) in [('nas', 'NAS'), ('seedbox', 'Seedbox')])
    ServerProfile(
      id: id,
      name: name,
      connection: TransmissionConnection(
        addresses: [Uri.parse('http://$id.example:9091/transmission/rpc')],
      ),
    ),
];

Future<void> _phone(WidgetTester tester) async {
  tester.view
    ..physicalSize = const Size(412, 892) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('the theme and the language change at once and are kept', (
    tester,
  ) async {
    await _phone(tester);
    final container = await pumpPeercat(tester, factory: FakeClientFactory({}));
    container.read(routerProvider).go('/settings');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).theme, ThemeChoice.dark);

    await tester.tap(find.text('Language'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Polski'));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).language, 'pl');
    expect(find.text('Ustawienia'), findsWidgets);
    expect(find.text('Settings'), findsNothing);
  });

  testWidgets('a default server for torrents covers magnet links and files, '
      'and asking again clears it', (tester) async {
    await _phone(tester);
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory({
        'nas': FakeClient(),
        'seedbox': FakeClient(serverId: 'seedbox'),
      }),
    );
    container.read(routerProvider).go('/settings/adding');
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'Seedbox'));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).defaultServers, {
      IntakeKind.magnet: 'seedbox',
      IntakeKind.torrent: 'seedbox',
    });

    await tester.tap(find.widgetWithText(ChoiceChip, 'Ask'));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).defaultServers, isEmpty);
  });

  testWidgets('a kind turned off in the associations is not opened from the '
      'system', (tester) async {
    await _phone(tester);
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory({
        'nas': FakeClient(),
        'seedbox': FakeClient(serverId: 'seedbox'),
      }),
    );
    container.read(routerProvider).go('/settings/associations');
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).disabledIntake, {
      IntakeKind.magnet,
      IntakeKind.metalink,
    });

    container.read(intakeProvider.notifier).addAll([
      MagnetLink(Uri.parse('magnet:?xt=urn:btih:${'a' * 40}')),
    ]);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Review and add'), findsNothing);
  });

  testWidgets('the dashboard sections can be hidden and put back to the '
      'defaults', (tester) async {
    await _phone(tester);
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory({
        'nas': FakeClient(),
        'seedbox': FakeClient(serverId: 'seedbox'),
      }),
    );
    container.read(routerProvider).go('/settings');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start screen and dashboard sections'));
    await tester.pumpAndSettle();

    final active = find.ancestor(
      of: find.text('Active'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: active, matching: find.byType(Switch)),
    );
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).hiddenSections, {
      DashboardSection.active,
    });

    await tester.tap(find.text('Restore defaults'));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).hiddenSections, isEmpty);
  });

  testWidgets('notifications are chosen per event and server, and events a '
      "server's program never reports have no box", (tester) async {
    await _phone(tester);
    final container = await pumpPeercat(
      tester,
      profiles: [
        _servers.first,
        const ServerProfile(
          id: 'computer',
          name: 'Computer',
          connection: DemoConnection(server: .computer),
        ),
      ],
      factory: FakeClientFactory({
        'nas': FakeClient(),
        'computer': FakeClient(serverId: 'computer', kind: .jdownloader),
      }),
    );
    container.read(routerProvider).go('/settings/notifications');
    await tester.pumpAndSettle();

    // Trackers for JDownloader, captchas and dialogs for Transmission.
    expect(find.text('—'), findsNWidgets(3));

    await tester.tap(find.bySemanticsLabel('Finished on NAS'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Added on Computer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quiet hours'));
    await tester.pumpAndSettle();

    final settings = container.read(settingsProvider);
    expect(
      settings.noticesOf('nas'),
      NoticeKind.defaults.difference({NoticeKind.finished}),
    );
    expect(settings.noticesOf('computer'), {
      ...NoticeKind.defaults,
      NoticeKind.added,
    });
    expect(settings.quietHours, isTrue);
    expect(find.text('From 11:00 PM'), findsOneWidget);
  });
}
