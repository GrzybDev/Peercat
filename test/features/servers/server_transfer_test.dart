import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/data/secret_store.dart';
import 'package:peercat/data/server_transfer.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/platform/mobile/qr_scanner.dart';

import '../../support/app_harness.dart';

final _nas = ServerProfile(
  id: 'nas',
  name: 'NAS',
  connection: TransmissionConnection(
    addresses: [Uri.parse('http://192.168.1.20:9091/transmission/rpc')],
    username: 'peercat',
  ),
);

/// A camera that reads one prepared code.
final class _Camera extends QrScanner {
  new(this.text);

  final String text;
  QrScanTexts? shown;

  @override
  Future<String?> scan(QrScanTexts texts) async {
    shown = texts;
    return text;
  }
}

// Lets the key derivation's isolate finish.
Future<void> _waitForIsolate(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
}

void main() {
  testWidgets('the servers page shows its servers as a QR code with the '
      'one-time code beside it', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pumpPeercat(
      tester,
      profiles: [_nas],
      settings: const AppSettings(startScreen: .transfers),
    );
    await tester.runAsync(
      () => container.read(secretStoreProvider).setPassword('nas', 'secret'),
    );
    container.read(routerProvider).go('/servers');
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Move to a phone'));
    await tester.pump();
    await _waitForIsolate(tester);

    final code = find.textContaining(
      RegExp(r'^[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$'),
    );
    expect(code, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('1 server ·'),
      ),
      findsOneWidget,
    );
    expect(find.text('Too many servers for one QR code'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(CustomPaint),
      ),
      findsWidgets,
    );
  });

  testWidgets('servers only this computer reaches stay here, and with only '
      'them there is nothing to move', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final desk = ServerProfile(
      id: 'desk',
      name: 'Desk',
      connection: JDownloaderLocalConnection(
        address: Uri.parse('http://127.0.0.1:3128'),
      ),
    );
    final container = await pumpPeercat(
      tester,
      profiles: [_nas, desk],
      settings: const AppSettings(startScreen: .transfers),
    );
    container.read(routerProvider).go('/servers');
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Move to a phone'));
    await tester.pump();
    await _waitForIsolate(tester);
    expect(find.textContaining('1 server ·'), findsOneWidget);
    expect(
      find.text(
        '1 server stays here: its address (localhost) works only on this '
        'computer',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    container.read(profilesProvider.notifier).remove('nas');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Move to a phone'), findsNothing);
  });

  testWidgets('a phone scans the servers and adds them with their passwords '
      'once the code fits', (tester) async {
    final text = ServerTransfer.encode(
      [TransferredServer(profile: _nas, password: 'secret')],
      'K7QF-9MZD',
      rounds: 1000,
    );
    final camera = _Camera(text);
    final container = await pumpPeercat(
      tester,
      settings: const AppSettings(startScreen: .transfers),
      overrides: [qrScannerProvider.overrideWithValue(camera)],
    );
    unawaited(container.read(routerProvider).push('/add'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Scan QR'));
    await tester.pumpAndSettle();
    expect(camera.shown!.title, 'Scan a QR code');
    expect(find.text('Servers from another device'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'k7qf 9mzz');
    await tester.tap(find.text('Add servers'));
    await _waitForIsolate(tester);
    expect(find.text('This code does not fit'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'k7qf 9mzd');
    await tester.tap(find.text('Add servers'));
    await _waitForIsolate(tester);
    await tester.pumpAndSettle();

    expect(container.read(profilesProvider).single.name, 'NAS');
    expect(
      await tester.runAsync(
        () => container.read(secretStoreProvider).password('nas'),
      ),
      'secret',
    );
    expect(find.text('Added 1 server'), findsOneWidget);
  });

  testWidgets('a scanned magnet link joins the add field', (tester) async {
    final container = await pumpPeercat(
      tester,
      settings: const AppSettings(startScreen: .transfers),
      overrides: [
        qrScannerProvider.overrideWithValue(
          _Camera(
            'magnet:?xt=urn:btih:9b3e71c0a1d2e3f405162738495a6b7c8d9e0f1a'
            '&dn=Moonlit+Alley',
          ),
        ),
      ],
    );
    unawaited(container.read(routerProvider).push('/add'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Scan QR'));
    await tester.pumpAndSettle();

    expect(find.textContaining('dn=Moonlit+Alley'), findsOneWidget);
    expect(find.text('Next: review'), findsOneWidget);
  });
}
