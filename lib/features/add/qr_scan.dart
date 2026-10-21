import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/mobile/qr_scanner.dart';

/// Scans a QR code with the camera.
///
/// [context] the page's context.
/// [ref] the page's reference.
/// Returns the code's text, or null when the user closed the camera.
Future<String?> scanQr(BuildContext context, WidgetRef ref) async {
  final scanner = ref.read(qrScannerProvider);
  if (scanner == null) return null;
  final strings = AppLocalizations.of(context);
  final text = await scanner.scan((
    title: strings.qrScan,
    hint: strings.qrHint,
    close: strings.close,
    torch: strings.qrTorch,
    denied: strings.qrDenied,
    noCamera: strings.qrNoCamera,
  ));
  return context.mounted ? text : null;
}
