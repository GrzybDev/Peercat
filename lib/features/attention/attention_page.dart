import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/attention/attention_tile.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// What the attention queue can show at once.
enum _Kind { all, captchas, dialogs, problems }

/// Everything that waits for a person on every server, captchas and
/// dialogs first.
class AttentionPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<AttentionPage> createState() => _AttentionPageState();
}

class _AttentionPageState extends ConsumerState<AttentionPage> {
  _Kind _kind = .all;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final entries = ref.watch(attentionProvider);
    final servers = {for (final entry in entries) entry.server.id}.length;
    bool matches(AttentionEntry entry, _Kind kind) => switch (kind) {
      .all => true,
      .captchas => entry is CaptchaEntry,
      .dialogs => entry is DialogEntry,
      .problems => entry is ProblemEntry,
    };
    final shown = [
      for (final e in entries)
        if (matches(e, _kind)) e,
    ];
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.back,
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
          icon: const Icon(Symbols.arrow_back_rounded),
        ),
        title: Column(
          crossAxisAlignment: .start,
          children: [
            Text(strings.sectionAttention),
            Text(
              '${strings.itemCount(entries.length)} · '
              '${strings.serverCount(servers)}',
              style: text.bodySmall!.copyWith(color: colors.muted),
            ),
          ],
        ),
      ),
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: .horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: Spacing.phoneMargin,
              ),
              children: [
                for (final (kind, label) in [
                  (_Kind.all, strings.allItems),
                  (_Kind.captchas, strings.stateCaptcha),
                  (_Kind.dialogs, strings.dialogs),
                  (_Kind.problems, strings.filterErrors),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selected: _kind == kind,
                      showCheckmark: true,
                      label: Text(
                        '$label  '
                        '${entries.where((e) => matches(e, kind)).length}',
                      ),
                      onSelected: (_) => setState(() => _kind = kind),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: .min,
                      spacing: 10,
                      children: [
                        Icon(
                          Symbols.task_alt_rounded,
                          size: 56,
                          color: colors.good,
                        ),
                        Text(strings.attentionEmpty, style: text.titleMedium),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      Spacing.phoneMargin,
                      4,
                      Spacing.phoneMargin,
                      24,
                    ),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: Spacing.cardGap),
                    itemBuilder: (context, index) {
                      // The first rows enter one after another.
                      final delay =
                          Motion.rowStagger *
                          index.clamp(0, Motion.rowStaggerLimit);
                      final total = Motion.rowIn + delay;
                      return TweenAnimationBuilder<double>(
                        key: ValueKey(shown[index].key),
                        tween: Tween(begin: 0, end: 1),
                        duration: motion(context, total),
                        curve: Interval(
                          delay.inMilliseconds / total.inMilliseconds,
                          1,
                          curve: Easing.standardDecelerate,
                        ),
                        builder: (context, t, child) => Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, (1 - t) * Motion.rowInOffset),
                            child: child,
                          ),
                        ),
                        child: AttentionTile(entry: shown[index]),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
