import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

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
}
