import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/attention/attention_tile.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_actions.dart';
import 'package:peercat/features/transfers/item_row.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Solving a captcha. While the page is open the server is asked to wait
/// longer; it closes by itself once the captcha is gone, as when someone
/// solved it elsewhere.
class CaptchaPage extends ConsumerStatefulWidget {
  /// Creates the page.
  ///
  /// [id] the captcha.
  const new({required this.id, super.key});

  /// The captcha.
  final ItemId id;

  @override
  ConsumerState<CaptchaPage> createState() => _CaptchaPageState();
}

class _CaptchaPageState extends ConsumerState<CaptchaPage> {
  // JDownloader drops a captcha nobody answered for about two minutes.
  static const _keepAlive = Duration(seconds: 30);

  final _controller = TextEditingController();
  Future<Uint8List>? _image;
  Timer? _timer;

  CaptchaSource? get _source =>
      switch (ref.read(sessionProvider(widget.id.serverId).notifier).client) {
        final CaptchaSource source => source,
        _ => null,
      };

  @override
  void initState() {
    super.initState();
    _image = _source?.captchaImage(widget.id);
    _timer = Timer.periodic(
      _keepAlive,
      (_) => _source?.keepCaptchaAlive(widget.id).ignore(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _send(ClientCommand command) {
    unawaited(ItemActions(ref, context).run([widget.id], (_) => command));
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final entry = ref.watch(captchaEntryProvider(widget.id));
    ref.listen(captchaEntryProvider(widget.id), (previous, next) {
      if (previous != null && next == null && context.mounted) context.pop();
    });
    final captcha = entry?.captcha;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.close,
          onPressed: context.pop,
          icon: const Icon(Symbols.close_rounded),
        ),
        title: Column(
          crossAxisAlignment: .start,
          children: [
            Text(
              strings.captchaTitle,
              style: text.titleLarge!.copyWith(fontSize: 20),
            ),
            if (entry != null)
              Text(
                [?entry.item?.name, entry.server.name].join(' · '),
                style: text.bodySmall!.copyWith(color: colors.muted),
              ),
          ],
        ),
        actions: [
          if (captcha != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: CountdownChip(until: captcha.expiresAt),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (captcha != null)
            Row(
              spacing: 8,
              children: [
                Chip(
                  avatar: const Icon(Symbols.language_rounded),
                  label: Text(captcha.host),
                  visualDensity: .compact,
                ),
                Text(
                  strings.captchaImage,
                  style: text.bodySmall!.copyWith(color: colors.muted),
                ),
              ],
            ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.tile),
            child: FutureBuilder(
              future: _image,
              builder: (context, snapshot) => AspectRatio(
                aspectRatio: 3.4,
                child: switch (snapshot.data) {
                  final Uint8List bytes => Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    semanticLabel: strings.captchaTitle,
                  ),
                  null => ColoredBox(color: colors.sunk),
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            spacing: 6,
            children: [
              Icon(Symbols.info_rounded, size: 16, color: colors.muted),
              Expanded(
                child: Text(
                  strings.captchaHint,
                  style: text.bodySmall!.copyWith(color: colors.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textAlign: .center,
            style: text.headlineSmall!.copyWith(letterSpacing: 6),
            textInputAction: .done,
            onSubmitted: (value) {
              if (value.trim().isNotEmpty) {
                _send(SolveCaptcha.text(widget.id, value.trim()));
              }
            },
          ),
          const SizedBox(height: 12),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _send(SkipCaptcha(widget.id, .newImage)),
                  icon: const Icon(Symbols.refresh_rounded),
                  label: Text(strings.newImage),
                ),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _send(SkipCaptcha(widget.id, .single)),
                  icon: const Icon(Symbols.skip_next_rounded),
                  label: Text(strings.skip),
                ),
              ),
            ],
          ),
          TextButton(
            onPressed: () => _send(SkipCaptcha(widget.id, .host)),
            child: Text(strings.skipHost),
          ),
          const SizedBox(height: 8),
          ListenableBuilder(
            listenable: _controller,
            builder: (context, _) => FilledButton(
              onPressed: _controller.text.trim().isEmpty
                  ? null
                  : () => _send(
                      SolveCaptcha.text(widget.id, _controller.text.trim()),
                    ),
              child: Text(strings.solve),
            ),
          ),
        ],
      ),
    );
  }
}
