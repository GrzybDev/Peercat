import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/platform/links.dart';

import '../../support/app_harness.dart';

final class _Browser extends LinkOpener {
  final opened = <Uri>[];

  @override
  Future<bool> open(Uri url) async {
    opened.add(url);
    return true;
  }
}

void main() {
  testWidgets('About gives the version, the copyright with no warranty, the '
      'licence text, the source of this version and the privacy page', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1200, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final browser = _Browser();
    final container = await pumpPeercat(
      tester,
      settings: const AppSettings(startScreen: .transfers),
      overrides: [linkOpenerProvider.overrideWithValue(browser)],
    );
    container.read(routerProvider).go('/settings/about');
    await tester.pumpAndSettle();

    expect(find.textContaining('Version $appBuildName'), findsOneWidget);
    expect(find.textContaining('absolutely no warranty'), findsOneWidget);

    await tester.tap(find.text('Source code'));
    await tester.tap(find.text('Privacy'));
    expect(browser.opened.map((url) => '$url'), [
      'https://github.com/GrzybDev/Peercat/tree/v$appBuildName',
      'https://grzyb.dev/peercat/privacy',
    ]);

    await tester.tap(find.text('Licence'));
    await tester.pumpAndSettle();
    expect(find.text('GNU GPL'), findsOneWidget);
    expect(
      find.text('GNU GENERAL PUBLIC LICENSE\nVersion 3, 29 June 2007'),
      findsOneWidget,
    );
    expect(find.text('Preamble'), findsOneWidget);
  });
}
