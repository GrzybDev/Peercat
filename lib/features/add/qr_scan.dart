import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/data/server_transfer.dart';
import 'package:peercat/features/add/add_input.dart';
import 'package:peercat/features/add/add_page.dart';
import 'package:peercat/features/servers/server_transfer_view.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/mobile/qr_scanner.dart';

/// Scans a QR code: servers from another device are added once their code
/// is typed, and anything else is handed back.
///
/// [context] the page's context.
/// [ref] the page's reference.
/// Returns the code's text unless it carried servers or the user closed the
/// camera.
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
  if (text == null || !context.mounted) return null;
  if (!ServerTransfer.isTransfer(text)) return text;
  await importServers(context, ref, text);
  return null;
}

/// Scans a QR code and reviews the links it holds.
///
/// [context] the page's context.
/// [ref] the page's reference.
Future<void> scanToAdd(BuildContext context, WidgetRef ref) async {
  final text = await scanQr(context, ref);
  if (text == null || !context.mounted) return;
  final groups = parseText(text);
  if (groups.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).qrNothing)),
    );
    return;
  }
  unawaited(context.push('/add', extra: AddIntake(groups: groups)));
}
