import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/features/add/add_input.dart';
import 'package:peercat/features/add/add_review.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The one entry for adding: a field that takes a magnet link, a hash or a
/// whole message; it recognises the groups and sends each to the server
/// that takes it.
class AddPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<AddPage> createState() => _AddPageState();
}

class _AddPageState extends ConsumerState<AddPage> {
  final _text = TextEditingController();
  List<AddGroup> _groups = const [];
  List<AddGroup>? _reviewing;

  @override
  void initState() {
    super.initState();
    _text.addListener(_parse);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _parse() => setState(() => _groups = parseText(_text.text));

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    _text.text = _text.text.isEmpty ? text : '${_text.text}\n$text';
  }

  void _close() => context.canPop() ? context.pop() : context.go('/');

  @override
  Widget build(BuildContext context) {
    final reviewing = _reviewing;
    if (reviewing != null) {
      return AddReview(
        groups: reviewing,
        onBack: () => setState(() => _reviewing = null),
        onDone: _close,
      );
    }
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final groups = _groups;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.close,
          onPressed: _close,
          icon: const Icon(Symbols.close_rounded),
        ),
        title: Text(strings.navAdd),
        actions: [
          TextButton.icon(
            onPressed: () => unawaited(_paste()),
            icon: const Icon(Symbols.content_paste_rounded),
            label: Text(strings.pasteLinks),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: [
              TextField(
                controller: _text,
                autofocus: true,
                minLines: 5,
                maxLines: 9,
                keyboardType: .multiline,
                style: PeercatTypography.mono.copyWith(
                  color: colors.ink,
                  fontSize: 13,
                ),
                decoration: InputDecoration(hintText: strings.addHint),
              ),
              MotionSize(
                duration: Motion.toggle * 2,
                alignment: Alignment.topCenter,
                child: groups.isEmpty
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        crossAxisAlignment: .stretch,
                        children: [
                          Overline(strings.recognised),
                          GroupCard(children: [_GroupSummary(groups: groups)]),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: groups.isEmpty
                      ? null
                      : () => setState(() => _reviewing = groups),
                  child: Text(strings.reviewGroups(groups.length)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupSummary extends ConsumerWidget {
  const new({required this.groups});

  final List<AddGroup> groups;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final first = groups.first;
    final (icon, title, detail) = switch (first) {
      MagnetGroup() => (
        Symbols.link_rounded,
        strings.magnetCount(groups.length),
        [for (final group in groups.cast<MagnetGroup>()) ?group.name]
            .join(', '),
      ),
    };
    final server = AddSender.defaultServer(ref, first);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        spacing: 12,
        children: [
          Icon(icon, color: colors.accent),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(title, style: text.titleSmall),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    maxLines: 3,
                    overflow: .ellipsis,
                    style: text.bodySmall!.copyWith(color: colors.muted),
                  ),
              ],
            ),
          ),
          if (server != null)
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: colors.line),
                borderRadius: BorderRadius.circular(Radii.smallChip),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Row(
                  mainAxisSize: .min,
                  spacing: 6,
                  children: [
                    Monogram(server),
                    Text(server.name, style: text.labelLarge),
                  ],
                ),
              ),
            )
          else
            Icon(Symbols.block_rounded, color: colors.muted),
        ],
      ),
    );
  }
}
