import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/platform/desktop/associations.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

/// A desktop whose defaults are a map of targets to program names.
class _FakeAssociations implements Associations {
  new({required this.setsDefaultItself, this.hasSystemPage = false});

  final defaults = <String, String>{
    'magnet': 'Transmission',
    '.torrent': 'Transmission',
  };
  final made = <List<String>>[];
  int systemPages = 0;

  @override
  final bool setsDefaultItself;

  @override
  final bool hasSystemPage;

  @override
  Future<void> sync({
    required Set<String> targets,
    required Set<String> known,
    required AssociationTexts texts,
  }) async {}

  @override
  Future<DefaultApp> defaultFor(String target) async =>
      switch (defaults[target]) {
        'Peercat' => (peercat: true, other: null),
        final other => (peercat: false, other: other),
      };

  @override
  Future<bool> makeDefault(List<String> targets) async {
    made.add(targets);
    if (setsDefaultItself) {
      for (final target in targets) {
        defaults[target] = 'Peercat';
      }
    }
    return setsDefaultItself;
  }

  @override
  Future<void> openSystemSettings() async => systemPages++;
}

Future<void> _desktop(WidgetTester tester) async {
  tester.view
    ..physicalSize = const Size(1280, 900)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('the first run offers to open magnet links and torrents until '
      'Peercat does', (tester) async {
    await _desktop(tester);
    final associations = _FakeAssociations(setsDefaultItself: true);
    await pumpPeercat(
      tester,
      factory: FakeClientFactory({}),
      overrides: [associationsProvider.overrideWithValue(associations)],
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Set as default'));
    await tester.pumpAndSettle();

    expect(associations.made, [
      ['magnet', '.torrent'],
    ]);
    expect(find.text('Set as default'), findsNothing);
  });

  testWidgets('each kind tells which program opens it, and becomes '
      "Peercat's on its own", (tester) async {
    await _desktop(tester);
    final associations = _FakeAssociations(
      setsDefaultItself: true,
      hasSystemPage: true,
    );
    final container = await pumpPeercat(
      tester,
      factory: FakeClientFactory({}),
      overrides: [associationsProvider.overrideWithValue(associations)],
    );
    container.read(routerProvider).go('/settings/associations');
    await tester.pumpAndSettle();

    expect(find.text('Default app now: Transmission'), findsNWidgets(2));
    expect(find.text('No default app is chosen'), findsNWidgets(2));

    await tester.tap(find.text('Set as default').first);
    await tester.pumpAndSettle();

    expect(associations.made, [
      ['magnet'],
    ]);
    expect(find.text('Peercat is the default app'), findsOneWidget);
    expect(find.text('Default app now: Transmission'), findsOneWidget);

    final systemPage = find.text('File associations in the system settings');
    await tester.ensureVisible(systemPage);
    await tester.pumpAndSettle();
    await tester.tap(systemPage);
    expect(associations.systemPages, 1);
  });

  testWidgets('where the system keeps the choice, the button opens its page '
      'and the status follows on return', (tester) async {
    await _desktop(tester);
    final associations = _FakeAssociations(setsDefaultItself: false);
    final container = await pumpPeercat(
      tester,
      factory: FakeClientFactory({}),
      overrides: [associationsProvider.overrideWithValue(associations)],
    );
    container.read(routerProvider).go('/settings/associations');
    await tester.pumpAndSettle();
    expect(find.text('File associations in the system settings'), findsNothing);

    await tester.tap(find.text('Set as default').first);
    await tester.pumpAndSettle();
    expect(find.text('Peercat is the default app'), findsNothing);

    associations.defaults['magnet'] = 'Peercat';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Peercat is the default app'), findsOneWidget);
  });
}
