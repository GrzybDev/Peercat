import 'dart:async';

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/add/add_page.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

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

  testWidgets('a magnet link copied in Peercat is not offered back', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const hash = '0123456789abcdef0123456789abcdef01234567';
    final client = FakeClient()
      ..results.add(
        Snapshot(
          items: [torrent(hash, name: 'Alpha')],
          stats: const ServerStats(),
        ),
      )
      ..itemDetails[hash] = TorrentDetails(
        item: torrent(hash, name: 'Alpha'),
        files: const [],
        trackers: const [],
        peers: const [],
        options: const TorrentOptions(
          downloadLimited: false,
          downloadLimit: 0,
          uploadLimited: false,
          uploadLimit: 0,
          ratioMode: .global,
          ratioLimit: 2,
          idleMode: .global,
          idleLimit: Duration(minutes: 30),
          peerLimit: 50,
          priority: .normal,
          honorsSessionLimits: true,
          queuePosition: 0,
        ),
        magnetLink: 'magnet:?xt=urn:btih:$hash&dn=Alpha',
      );
    await pumpPeercat(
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
      settings: const AppSettings(
        suggestClipboard: true,
        startScreen: .transfers,
        transfersView: .table,
      ),
      factory: FakeClientFactory({'nas': client}),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alpha').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy magnet link'));
    await tester.pumpAndSettle();
    expect(clipboard, 'magnet:?xt=urn:btih:$hash&dn=Alpha');
    await resume(tester);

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
