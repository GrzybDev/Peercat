import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/features/add/add_page.dart';

import '../../support/app_harness.dart';

void main() {
  late String? clipboard;
  late int reads;

  setUp(() {
    clipboard = null;
    reads = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          switch (call.method) {
            case 'Clipboard.setData':
              clipboard = (call.arguments as Map)['text'] as String?;
            case 'Clipboard.getData':
              reads++;
              return clipboard == null ? null : {'text': clipboard};
          }
          return null;
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  Future<void> resume(WidgetTester tester) async {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }

  testWidgets('a copied magnet link is offered once as Peercat comes back, '
      'and the offer opens it for review', (tester) async {
    clipboard =
        'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567'
        '&dn=Alpha';
    await pumpPeercat(
      tester,
      settings: const AppSettings(suggestClipboard: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add “Alpha” from the clipboard?'), findsOne);

    ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
        .hideCurrentSnackBar();
    await resume(tester);
    expect(find.textContaining('from the clipboard'), findsNothing);

    clipboard = 'https://files.example.org/a.zip https://files.example.org/b';
    await resume(tester);
    expect(find.text('Add 2 links from the clipboard?'), findsOne);

    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.byType(AddPage), findsOne);
  });

  testWidgets('nothing is offered over the add flow, which every screen opens '
      'on top of itself', (tester) async {
    final container = await pumpPeercat(
      tester,
      settings: const AppSettings(suggestClipboard: true),
    );
    await tester.pumpAndSettle();
    unawaited(container.read(routerProvider).push('/add'));
    await tester.pumpAndSettle();

    clipboard = 'https://files.example.org/a.zip https://files.example.org/b';
    await resume(tester);

    expect(find.byType(AddPage), findsOne);
    expect(find.textContaining('from the clipboard'), findsNothing);
  });

  testWidgets('nothing is read from the clipboard while the setting is off', (
    tester,
  ) async {
    clipboard = 'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567';
    await pumpPeercat(tester);
    await tester.pumpAndSettle();
    await resume(tester);

    expect(reads, 0);
    expect(find.textContaining('from the clipboard'), findsNothing);
  });
}
