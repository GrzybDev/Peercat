import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/server.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

final _nas = ServerProfile(
  id: 'nas',
  name: 'NAS',
  connection: TransmissionConnection(
    addresses: [Uri.parse('http://192.168.1.20:9091/transmission/rpc')],
  ),
);

FakeClient _client() => FakeClient()
  ..results.add(
    Snapshot(
      items: [
        torrent('a', name: 'Alpha', progress: 0.2),
        torrent('b', name: 'Bravo', progress: 0.9),
        torrent('c', name: 'Charlie'),
        torrent('d', name: 'Delta', progress: 0.7),
      ],
      stats: const ServerStats(),
    ),
  );

Future<(FakeClient, ProviderContainer)> _open(WidgetTester tester) async {
  tester.view
    ..physicalSize = const Size(1440, 900)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = _client();
  final container = await pumpPeercat(
    tester,
    profiles: [_nas],
    settings: const AppSettings(
      startScreen: .transfers,
      transfersView: .table,
      sort: .name,
      descending: false,
    ),
    factory: FakeClientFactory({'nas': client}),
  );
  await tester.pumpAndSettle();
  return (client, container);
}

List<String> _names(WidgetTester tester) {
  double top(String name) => tester.getTopLeft(find.text(name).first).dy;
  return ['Alpha', 'Bravo', 'Charlie', 'Delta']
    ..sort((a, b) => top(a).compareTo(top(b)));
}

void main() {
  testWidgets('a column header sorts the table and a second click turns the '
      'order round', (tester) async {
    await _open(tester);
    expect(_names(tester), ['Alpha', 'Bravo', 'Charlie', 'Delta']);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(_names(tester), ['Bravo', 'Delta', 'Charlie', 'Alpha']);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(_names(tester), ['Alpha', 'Charlie', 'Delta', 'Bravo']);
  });

  testWidgets('a column chosen in the columns menu is kept in the '
      'settings', (tester) async {
    final (_, container) = await _open(tester);

    await tester.tap(find.text('Columns'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxMenuButton, 'Added'));
    await tester.pumpAndSettle();
    expect(
      container.read(settingsProvider).tableColumns,
      contains(TableColumn.added),
    );
  });
}
