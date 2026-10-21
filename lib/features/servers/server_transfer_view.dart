import 'dart:async';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/data/secret_store.dart';
import 'package:peercat/data/server_transfer.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:qr/qr.dart';

/// Whether there are servers to move to another device: any but the sample
/// ones and those that only this device reaches.
///
/// [profiles] the server profiles.
bool canTransfer(List<ServerProfile> profiles) =>
    _movable(profiles).moved.isNotEmpty;

/// Shows the servers with their kept secrets as a QR code, encrypted with a
/// one-time code shown beside it.
///
/// [context] the page's context.
/// [ref] the page's reference.
Future<void> showServerTransfer(BuildContext context, WidgetRef ref) async {
  final secrets = ref.read(secretStoreProvider);
  final (:moved, :left) = _movable(ref.read(profilesProvider));
  final servers = [
    for (final profile in moved)
      TransferredServer(
        profile: profile,
        password: await secrets.password(profile.id),
        myJDownloader: await secrets.myJDownloader(profile.id),
      ),
  ];
  final code = ServerTransfer.newCode();
  final text = _encodeApart(servers, code);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => _TransferDialog(
      count: servers.length,
      left: left,
      code: code,
      text: text,
    ),
  );
}

// The servers as another device reaches them, and how many of them stay as
// only this device reaches them; the samples do neither.
({List<ServerProfile> moved, int left}) _movable(List<ServerProfile> profiles) {
  final own = [
    for (final profile in profiles)
      if (profile.connection is! DemoConnection) profile,
  ];
  final moved = [
    for (final profile in own) ?ServerTransfer.forAnotherDevice(profile),
  ];
  return (moved: moved, left: own.length - moved.length);
}

/// Asks for the one-time code of servers that another device shows as a QR
/// code, then adds them with their secrets.
///
/// [context] the page's context.
/// [ref] the page's reference.
/// [text] the scanned QR code's text.
Future<void> importServers(
  BuildContext context,
  WidgetRef ref,
  String text,
) async {
  final servers = await showDialog<List<TransferredServer>>(
    context: context,
    builder: (context) => _CodeDialog(text: text),
  );
  if (servers == null || servers.isEmpty || !context.mounted) return;
  final secrets = ref.read(secretStoreProvider);
  final profiles = ref.read(profilesProvider.notifier);
  for (final server in servers) {
    // The secrets come first, so the session that the profile starts finds
    // them.
    await secrets.setPassword(server.profile.id, server.password);
    await secrets.setMyJDownloader(server.profile.id, server.myJDownloader);
    profiles.save(server.profile);
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        AppLocalizations.of(context).serversImported(servers.length),
      ),
    ),
  );
  context.go('/');
}

// Deriving the key takes a moment, which the dialog's frames should not. The
// closures are made here, where they take nothing but their arguments along.
Future<String> _encodeApart(List<TransferredServer> servers, String code) =>
    Isolate.run(() => ServerTransfer.encode(servers, code));

Future<List<TransferredServer>> _decodeApart(String text, String code) =>
    Isolate.run(() => ServerTransfer.decode(text, code));

class _TransferDialog extends StatelessWidget {
  const new({
    required this.count,
    required this.left,
    required this.code,
    required this.text,
  });

  final int count;
  final int left;
  final String code;
  final Future<String> text;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final theme = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(strings.transferTitle),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: .min,
          spacing: 14,
          children: [
            FutureBuilder(
              future: text,
              builder: (context, snapshot) => AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: switch (snapshot) {
                  AsyncSnapshot(hasData: true, :final data?) => _QrImage(data),
                  AsyncSnapshot(hasError: true) => SizedBox(
                    height: 120,
                    child: Center(child: Text(strings.transferTooMany)),
                  ),
                  _ => const SizedBox.square(
                    dimension: 280,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                },
              ),
            ),
            SelectableText(
              code,
              style: PeercatTypography.mono.copyWith(
                fontSize: 28,
                fontWeight: FontWeight.w600,
                letterSpacing: 2,
                color: colors.ink,
              ),
            ),
            Text(
              '${strings.serverCount(count)} · ${strings.transferSteps}',
              textAlign: .center,
              style: theme.bodyMedium!.copyWith(color: colors.ink2),
            ),
            if (left > 0)
              Text(
                strings.transferLocalStays(left),
                textAlign: .center,
                style: theme.bodyMedium!.copyWith(color: colors.ink2),
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.close),
        ),
      ],
    );
  }
}

class _QrImage extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final QrImage image;
    try {
      image = QrImage(
        QrCode(payload: QrPayload.fromString(text), errorCorrectLevel: .low),
      );
    } on InputTooLongException {
      return SizedBox(
        height: 120,
        child: Center(
          child: Text(AppLocalizations.of(context).transferTooMany),
        ),
      );
    }
    // Dark modules on white in both themes: scanners expect that contrast.
    return Container(
      width: 280,
      height: 280,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: CustomPaint(painter: _QrPainter(image)),
    );
  }
}

class _QrPainter extends CustomPainter {
  new(this.image);

  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    final count = image.moduleCount;
    final module = size.shortestSide / count;
    final dark = Paint()..color = const Color(0xFF0B0F14);
    final path = Path();
    for (var row = 0; row < count; row++) {
      for (var column = 0; column < count; column++) {
        if (image.isDark(row, column)) {
          path.addRect(
            Rect.fromLTWH(column * module, row * module, module, module),
          );
        }
      }
    }
    canvas.drawPath(path, dark);
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.image != image;
}

class _CodeDialog extends StatefulWidget {
  const new({required this.text});

  final String text;

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _code = TextEditingController();
  String? _error;
  var _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final strings = AppLocalizations.of(context);
    final text = widget.text;
    final code = _code.text;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final servers = await _decodeApart(text, code);
      if (mounted) Navigator.pop(context, servers);
    } on WrongTransferCode {
      if (mounted) setState(() => _error = strings.transferWrongCode);
    } on FormatException {
      if (mounted) setState(() => _error = strings.transferUnreadable);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return AlertDialog(
      icon: const Icon(Symbols.qr_code_2_rounded),
      title: Text(strings.importTitle),
      content: SizedBox(
        width: 360,
        child: TextField(
          controller: _code,
          autofocus: true,
          enabled: !_busy,
          textCapitalization: .characters,
          style: PeercatTypography.mono.copyWith(fontSize: 20),
          onSubmitted: (_) => unawaited(_open()),
          decoration: InputDecoration(
            labelText: strings.transferCode,
            hintText: 'XXXX-XXXX',
            helperText: strings.importBody,
            errorText: _error,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : () => unawaited(_open()),
          child: Text(strings.importAdd),
        ),
      ],
    );
  }
}
