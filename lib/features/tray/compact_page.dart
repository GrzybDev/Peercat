import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/widgets/cat_logo.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/app/widgets/turtle_icon.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/attention/attention_tile.dart';
import 'package:peercat/features/dashboard/dashboard_page.dart';
import 'package:peercat/features/dashboard/speed_figure.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/stats/speed_chart.dart';
import 'package:peercat/features/transfers/item_row.dart';
import 'package:peercat/features/transfers/transfer_list.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';

/// The small window above the tray icon: speeds, the chart, what needs
/// attention, handled from here, and what is active, with pausing and the
/// slow mode for every server.
class CompactTrayPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  // Rows the window has room for without scrolling.
  static const _attentionShown = 2;
  static const _activeShown = 4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final totals = ref.watch(totalsProvider);
    final attention = ref.watch(attentionProvider);
    final active = ref.watch(activeItemsProvider(null)).ids.toList();
    final histories = [
      for (final profile in ref.watch(profilesProvider))
        ref.watch(speedHistoryProvider(profile.id)),
    ];
    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          _Header(totals: totals),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              children: [
                Wrap(
                  spacing: 16,
                  crossAxisAlignment: .end,
                  children: [
                    SpeedFigure(
                      rate: totals.downloadRate,
                      direction: .down,
                      style: text.headlineMedium!,
                    ),
                    SpeedFigure(
                      rate: totals.uploadRate,
                      direction: .up,
                      style: text.titleLarge!,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 72,
                  child: SpeedChart(histories: histories, labels: false),
                ),
                if (attention.isNotEmpty) ...[
                  SectionHeader(
                    strings.sectionAttention,
                    count: attention.length,
                    urgent: true,
                    action: strings.seeAll,
                    onAction: () => context.push('/attention'),
                  ),
                  GroupCard(
                    children: [
                      for (final entry in attention.take(_attentionShown))
                        AttentionTile(entry: entry, dense: true),
                    ],
                  ),
                ],
                SectionHeader(
                  strings.sectionActive,
                  count: active.length,
                  action: strings.allTransfers,
                  onAction: () => unawaited(_openFull(ref, '/transfers')),
                ),
                if (active.isEmpty)
                  Text(
                    strings.nothingActive,
                    style: text.bodyMedium!.copyWith(color: colors.muted),
                  )
                else
                  GroupCard(
                    children: [
                      for (final id in active.take(_activeShown))
                        ItemRow(
                          id,
                          density: .compact,
                          showServer: totals.servers > 1,
                          onTap: () {
                            ref.read(focusedItemProvider.notifier).focused = id;
                            unawaited(_openFull(ref, '/transfers'));
                          },
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const _Controls(),
        ],
      ),
    );
  }
}

/// Opens the full window on a page.
///
/// [ref] reads the window and the router.
/// [route] the page.
Future<void> _openFull(WidgetRef ref, String route) async {
  await ref.read(desktopServicesProvider)?.window.show();
  if (ref.context.mounted) ref.context.go(route);
}

class _Header extends ConsumerWidget {
  const new({required this.totals});

  final Totals totals;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 4),
      child: Row(
        spacing: 8,
        children: [
          const CatLogo(size: 20),
          Text(strings.appTitle, style: text.titleMedium),
          if (totals.servers > 0)
            const Flexible(child: ConnectedPill())
          else
            const Spacer(),
          IconButton(
            tooltip: strings.trayOpen,
            onPressed: () =>
                unawaited(ref.read(desktopServicesProvider)?.window.show()),
            icon: const Icon(Symbols.open_in_new_rounded),
          ),
          IconButton(
            tooltip: strings.navSettings,
            onPressed: () => unawaited(_openFull(ref, '/settings')),
            icon: const Icon(Symbols.settings_rounded),
          ),
        ],
      ),
    );
  }
}

/// Pausing everything and the slow mode, for every server that offers them.
class _Controls extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final sessions = [
      for (final entry in ref.watch(allSessionsProvider))
        if (entry.$2.isConnected) entry,
    ];
    List<(ServerProfile, SessionState)> those(Capability capability) => [
      for (final entry in sessions)
        if (entry.$2.info!.capabilities.contains(capability)) entry,
    ];
    final startStop = those(.globalStartStop);
    final slow = those(.alternativeSpeed);
    final slowOn = slow
        .where((entry) => entry.$2.stats.alternativeSpeed ?? false)
        .length;
    void each(
      List<(ServerProfile, SessionState)> targets,
      ClientCommand command,
    ) {
      for (final (profile, _) in targets) {
        unawaited(
          ref
              .read(sessionProvider(profile.id).notifier)
              .execute(command)
              // A server that refuses shows it in its own state.
              .catchError((Object _) {}),
        );
      }
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: startStop.isEmpty
                    ? null
                    : () => each(startStop, const ControlDownloads(.stop)),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Symbols.pause_rounded),
                label: Text(
                  strings.trayPauseAll,
                  maxLines: 1,
                  overflow: .ellipsis,
                ),
              ),
            ),
            Expanded(
              child: OutlinedButton(
                onPressed: slow.isEmpty
                    ? null
                    : () => each(
                        slow,
                        SetAlternativeSpeed(enabled: slowOn < slow.length),
                      ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.only(left: 10, right: 2),
                ),
                child: Row(
                  spacing: 6,
                  children: [
                    TurtleIcon(
                      size: 18,
                      color: slowOn > 0 ? colors.accent : null,
                    ),
                    Expanded(
                      child: Text(
                        slowOn > 0 && slowOn < slow.length
                            ? '${strings.turtleModeShort} '
                                  '${strings.activeOf(slowOn, slow.length)}'
                            : strings.turtleModeShort,
                        maxLines: 1,
                        overflow: .ellipsis,
                      ),
                    ),
                    // The switch only shows the state; the button toggles it.
                    IgnorePointer(
                      child: Switch(
                        value: slow.isNotEmpty && slowOn == slow.length,
                        materialTapTargetSize: .shrinkWrap,
                        onChanged: slow.isEmpty ? null : (_) {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
