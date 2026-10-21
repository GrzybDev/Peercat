import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/platform/mobile/qr_scanner.dart';

import '../../support/app_harness.dart';

/// A camera that reads one prepared code.
final class _Camera extends QrScanner {
  new(this.text);

  final String text;

  @override
  Future<String?> scan(QrScanTexts texts) async => text;
}

void main() {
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
