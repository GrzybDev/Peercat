import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_actions.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The bar that replaces the title while items are selected.
class SelectionBar extends ConsumerWidget implements PreferredSizeWidget {
  /// Creates the bar.
  ///
  /// [selection] the selected items.
  /// [scope] the server whose list is shown, or null for all servers.
  const new({required this.selection, required this.scope, super.key});

  /// The selected items.
  final Set<ItemId> selection;

  /// The server whose list is shown, or null for all servers.
  final String? scope;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final items = ItemActions(ref, context).itemsOf(selection);
    final torrents = items.where((i) => i.extras is TorrentExtras).length;
    final packages = items.length - torrents;
    return AppBar(
      backgroundColor: colors.accentSoft,
      leading: IconButton(
        tooltip: strings.close,
        onPressed: ref.read(selectionProvider.notifier).clear,
        icon: const Icon(Symbols.close_rounded),
      ),
      titleSpacing: 0,
      title: Column(
        crossAxisAlignment: .start,
        children: [
          Text(
            strings.selectedCount(selection.length),
            style: text.titleLarge!.copyWith(fontSize: 20),
          ),
          Text(
            [
              if (torrents > 0) strings.torrentCount(torrents),
              if (packages > 0) strings.packageCount(packages),
            ].join(' · '),
            style: text.bodySmall!.copyWith(color: colors.accentText),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: strings.selectAll,
          onPressed: () => ref
              .read(selectionProvider.notifier)
              .set(ref.read(listingProvider(scope)).ids),
          icon: const Icon(Symbols.select_all_rounded),
        ),
      ],
    );
  }
}

/// The size of the selected items, how much of it is done and what is left.
class SelectionSummary extends ConsumerWidget {
  /// Creates the summary.
  ///
  /// [selection] the selected items.
  const new({required this.selection, super.key});

  /// The selected items.
  final Set<ItemId> selection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final formats = Formats.of(context);
    final items = ItemActions(ref, context).itemsOf(selection);
    final size = items.fold<int>(0, (sum, i) => sum + (i.sizeBytes ?? 0));
    final done = items.fold<int>(0, (sum, i) => sum + (i.doneBytes ?? 0));
    return Container(
      color: colors.accentSoft,
      padding: const EdgeInsets.fromLTRB(
        Spacing.phoneMargin,
        8,
        Spacing.phoneMargin,
        8,
      ),
      child: Text(
        [
          strings.selectionTotal(formats.bytes(size)),
          strings.selectionDone(formats.percent(size == 0 ? 0 : done / size)),
          strings.selectionLeft(formats.bytes(size - done)),
        ].join('   '),
        style: Theme.of(context).textTheme.bodySmall!
            .copyWith(color: colors.accentText, fontWeight: .w600),
      ),
    );
  }
}

/// The actions for the selected items; those not every selected item
/// supports are dimmed, and tapping one says why.
class SelectionActions extends ConsumerWidget {
  /// Creates the actions.
  ///
  /// [selection] the selected items.
  const new({required this.selection, super.key});

  /// The selected items.
  final Set<ItemId> selection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final actions = ItemActions(ref, context);
    final ids = selection.toList();
    final items = actions.itemsOf(ids);
    final allRunning = items.every((i) => isRunning(i.state));
    final allStopped = items.every((i) => !isRunning(i.state));
    final startable = items.any(
      (i) => !isRunning(i.state) && !hasNothingToStart(i),
    );
    final allWaiting = items.every((i) => i.state == .collected);
    Widget action(
      IconData icon,
      String label,
      VoidCallback onTap, {
      String? unavailable,
    }) => Expanded(
      child: InkWell(
        onTap: unavailable == null ? onTap : () => actions.explain(unavailable),
        child: Opacity(
          opacity: unavailable == null ? 1 : PeercatColors.disabledOpacity,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: .min,
              spacing: 4,
              children: [
                Icon(icon, color: colors.ink2),
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(fontWeight: .w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Material(
      color: colors.surface,
      child: SafeArea(
        top: false,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.line)),
          ),
          child: Row(
            children: [
              action(
                Symbols.play_arrow_rounded,
                allWaiting ? strings.start : strings.actionResume,
                () => unawaited(actions.start(ids)),
                unavailable: startable
                    ? null
                    : allRunning
                    ? strings.allRunningReason
                    : strings.linksAllGoneReason,
              ),
              action(
                Symbols.pause_rounded,
                strings.actionPause,
                () => unawaited(actions.pause(ids)),
                unavailable: !allStopped
                    ? null
                    : allWaiting
                    ? strings.pauseWaitingReason
                    : strings.allStoppedReason,
              ),
              action(
                Symbols.vertical_align_top_rounded,
                strings.actionQueue,
                () => unawaited(actions.moveInQueue(ids, .top)),
                unavailable: actions.can(ids, .queueMove)
                    ? null
                    : strings.unsupportedReason,
              ),
              action(
                Symbols.delete_rounded,
                strings.actionRemove,
                () => unawaited(actions.remove(ids)),
              ),
              action(
                Symbols.more_horiz_rounded,
                strings.actionMore,
                () => unawaited(_more(context, ref, items)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _more(
    BuildContext context,
    WidgetRef ref,
    List<DownloadItem> items,
  ) {
    final strings = AppLocalizations.of(context);
    final actions = ItemActions(ref, context);
    final ids = [for (final item in items) item.id];
    final torrents = [
      for (final i in items)
        if (i.extras is TorrentExtras) i.id,
    ];
    final packages = items.length - torrents.length;
    final waiting = items.where((i) => i.state == .collected).length;
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) {
        Widget tile(
          IconData icon,
          String title,
          String? subtitle,
          VoidCallback? onTap,
        ) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          enabled: onTap != null,
          onTap: onTap == null
              ? null
              : () {
                  Navigator.pop(sheet);
                  onTap();
                },
        );
        final onlyTorrents = packages > 0
            ? strings.onlyTorrentsReason(packages)
            : null;
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              ListTile(
                title: Text(
                  '${strings.actionMore} · '
                  '${strings.selectedCount(items.length)}',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              // A start gives a waiting package a new id, which a forced
              // start cannot follow.
              tile(
                Symbols.fast_forward_rounded,
                strings.actionForceStart,
                waiting > 0
                    ? strings.forceStartWaitingReason(waiting)
                    : strings.actionForceStartHint,
                waiting == 0 && actions.can(ids, .forceStart)
                    ? () => unawaited(actions.start(ids, force: true))
                    : null,
              ),
              ListTile(
                leading: const Icon(Symbols.format_list_numbered_rounded),
                title: Text(strings.actionQueue),
                trailing: Row(
                  mainAxisSize: .min,
                  children: [
                    for (final (move, icon, label) in [
                      (
                        QueueMove.top,
                        Symbols.vertical_align_top_rounded,
                        strings.queueTop,
                      ),
                      (
                        QueueMove.up,
                        Symbols.arrow_upward_rounded,
                        strings.queueUp,
                      ),
                      (
                        QueueMove.down,
                        Symbols.arrow_downward_rounded,
                        strings.queueDown,
                      ),
                      (
                        QueueMove.bottom,
                        Symbols.vertical_align_bottom_rounded,
                        strings.queueBottom,
                      ),
                    ])
                      IconButton.filledTonal(
                        tooltip: label,
                        onPressed: () {
                          Navigator.pop(sheet);
                          unawaited(actions.moveInQueue(ids, move));
                        },
                        icon: Icon(icon),
                      ),
                  ],
                ),
              ),
              const Divider(),
              tile(
                Symbols.fact_check_rounded,
                strings.actionVerify,
                onlyTorrents ?? strings.actionVerifyHint,
                onlyTorrents == null
                    ? () => unawaited(actions.run(ids, VerifyItems.new))
                    : null,
              ),
              tile(
                Symbols.campaign_rounded,
                strings.actionReannounce,
                onlyTorrents ?? strings.actionReannounceHint,
                onlyTorrents == null
                    ? () => unawaited(actions.run(ids, ReannounceItems.new))
                    : null,
              ),
              if (packages > 0 && torrents.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: FilledButton.tonal(
                          onPressed: () {
                            Navigator.pop(sheet);
                            ref.read(selectionProvider.notifier).set(torrents);
                          },
                          child: Text(strings.onlyTorrents(torrents.length)),
                        ),
                      ),
                      Expanded(
                        child: FilledButton.tonal(
                          onPressed: () {
                            Navigator.pop(sheet);
                            ref
                                .read(selectionProvider.notifier)
                                .set(ids.where((id) => !torrents.contains(id)));
                          },
                          child: Text(strings.onlyPackages(packages)),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
