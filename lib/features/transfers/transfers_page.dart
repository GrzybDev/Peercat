import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/turtle_icon.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/dashboard/speed_figure.dart';
import 'package:peercat/features/details/details_page.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/sessions/reconnect_banner.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/sessions/ticking.dart';
import 'package:peercat/features/transfers/filter_sheet.dart';
import 'package:peercat/features/transfers/item_actions.dart';
import 'package:peercat/features/transfers/transfer_list.dart';
import 'package:peercat/features/transfers/transfer_table.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The transfers of every server in one list.
class TransfersPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final listing = ref.watch(listingProvider(null));
    final totals = ref.watch(totalsProvider);
    final filters = ref.watch(transferFilterProvider.select((f) => f.count));
    final shown = listing.ids.length;
    final subtitle = [
      if (filters > 0)
        '${strings.itemsOf(shown, listing.total)} · '
            '${strings.filtersOn(filters)}'
      else
        strings.itemCount(listing.total),
      '↓${formats.speed(totals.downloadRate)}',
      '↑${formats.speed(totals.uploadRate)}',
    ].join(' · ');
    return _TransfersFrame(
      scope: null,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Column(
          crossAxisAlignment: .start,
          children: [
            Text(strings.navTransfers),
            Text(
              subtitle,
              style: text.bodySmall!.copyWith(color: colors.muted),
            ),
          ],
        ),
        actions: [
          if (AppLayout.of(context).isDesktop) const _ViewToggle(),
          IconButton(
            tooltip: strings.sortAndView,
            onPressed: () => unawaited(showSortSheet(context)),
            icon: const Icon(Symbols.sort_rounded),
          ),
          IconButton(
            tooltip: strings.select,
            onPressed: () =>
                ref.read(selectionProvider.notifier).set(listing.ids.take(1)),
            icon: const Icon(Symbols.checklist_rounded),
          ),
        ],
      ),
      header: [
        SearchRow(hint: strings.searchAll),
        const QuickFilters(),
      ],
    );
  }
}

/// One server's list, opened from its card, with its numbers and the
/// actions for the whole server.
class ServerPage extends ConsumerWidget {
  /// Creates the page.
  ///
  /// [id] the server profile's id.
  const new({required this.id, super.key});

  /// The server profile's id.
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final profile = ref.watch(
      profilesProvider.select((p) => p.firstWhereOrNull((p) => p.id == id)),
    );
    if (profile == null) return const Scaffold();
    final (info, away, updatedAt) = ref.watch(
      sessionProvider(id)
          .select((s) => (s.info, s.hasData && !s.isConnected, s.updatedAt)),
    );
    Widget subtitle([String? age]) => Text(
      [
        if (info != null) '${programName(strings, info.kind)} ${info.version}',
        if (age != null)
          age
        else if (info?.route case final route?)
          Uri.tryParse(route)?.host ?? route,
      ].join(' · '),
      maxLines: 1,
      overflow: .ellipsis,
      style: text.bodySmall!.copyWith(color: colors.muted),
    );
    return _TransfersFrame(
      scope: id,
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.back,
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
          icon: const Icon(Symbols.arrow_back_rounded),
        ),
        titleSpacing: 0,
        title: Row(
          spacing: 10,
          children: [
            Monogram(profile, size: 30),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(
                    profile.name,
                    style: text.titleLarge!.copyWith(fontSize: 21),
                  ),
                  if (away && updatedAt != null)
                    Ticking.age(
                      since: updatedAt,
                      builder: (context, now) => subtitle(
                        strings.dataAge(
                          Formats.of(context)
                              .duration(now.difference(updatedAt)),
                        ),
                      ),
                    )
                  else
                    subtitle(),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (AppLayout.of(context).isDesktop) const _ViewToggle(),
          IconButton(
            tooltip: strings.sortAndView,
            onPressed: () => unawaited(showSortSheet(context)),
            icon: const Icon(Symbols.sort_rounded),
          ),
        ],
      ),
      header: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ReconnectBanner(profile),
        ),
        _ServerSummary(profile: profile),
        SearchRow(hint: strings.searchOn(profile.name)),
        QuickFilters(scope: id),
      ],
    );
  }
}

/// The list with its header, selection bars and, on a desktop, the details
/// panel beside it.
class _TransfersFrame extends ConsumerWidget {
  const new({required this.scope, required this.appBar, required this.header});

  final String? scope;
  final PreferredSizeWidget appBar;
  final List<Widget> header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = this.scope;
    final away =
        scope != null &&
        ref.watch(
          sessionProvider(scope).select((s) => s.hasData && !s.isConnected),
        );
    final selection = ref.watch(selectionProvider);
    final layout = AppLayout.of(context);
    final focused = ref.watch(focusedItemProvider);
    final colors = PeercatColors.of(context);
    final list = Column(
      crossAxisAlignment: .stretch,
      children: [
        ...header,
        MotionSize(
          duration: Motion.toggle,
          child: selection.isEmpty
              ? const SizedBox(width: double.infinity)
              : _SelectionSummary(selection: selection),
        ),
        Divider(height: 1, thickness: 1, color: colors.line),
        // The last data stays while the server is away, dimmed.
        Expanded(
          child: AnimatedOpacity(
            duration: motion(context, Motion.toggle),
            opacity: away ? 0.55 : 1,
            child: TransferList(scope: scope),
          ),
        ),
      ],
    );
    final table =
        layout.isDesktop &&
        ref.watch(settingsProvider.select((s) => s.transfersView)) == .table;
    final body = table
        ? _TableMode(scope: scope, header: header)
        : layout.isDesktop
        ? Row(
            crossAxisAlignment: .stretch,
            children: [
              SizedBox(width: layout == .wide ? 460 : 400, child: list),
              VerticalDivider(width: 1, thickness: 1, color: colors.line),
              Expanded(
                child: AnimatedSwitcher(
                  duration: motion(context, Motion.toggle),
                  child: focused == null
                      ? const _NoFocus()
                      : DetailsPage(
                          key: ValueKey(focused),
                          id: focused,
                          embedded: true,
                        ),
                ),
              ),
            ],
          )
        : list;
    return PopScope(
      canPop: selection.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(selectionProvider.notifier).clear();
      },
      child: Scaffold(
        appBar: selection.isEmpty
            ? appBar
            : _SelectionBar(selection: selection, scope: scope),
        body: body,
        bottomNavigationBar: AnimatedSwitcher(
          duration: motion(context, Motion.toggle),
          child: selection.isEmpty
              ? const SizedBox(width: double.infinity)
              : _SelectionActions(selection: selection),
        ),
      ),
    );
  }
}

/// The table with the filters beside it and the details beside or below
/// it; F11 and F12 show and hide the two.
class _TableMode extends ConsumerWidget {
  const new({required this.scope, required this.header});

  // Beside the details the table keeps room for its name and a few columns;
  // a narrower window has the details below it.
  static const _besideDetails = 420.0;
  static const _narrowestTable = 480.0;

  // Below the table the details give way in a low window, so that the table
  // keeps its header and a few rows, down to the least they can show.
  static const _belowDetails = 320.0;
  static const _lowestDetails = 160.0;
  static const double _shortestTable = 31 + 3 * Sizes.tableRow;

  // A narrower toolbar has room for the columns button's icon alone.
  static const _labelledToolbar = 640.0;

  final String? scope;
  final List<Widget> header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final focused = ref.watch(focusedItemProvider);
    final targets = ref.watch(tableTargetsProvider);
    final (details, filters, detailsBelow) = ref.watch(
      settingsProvider.select(
        (s) => (s.tableDetails, s.tableFilters, s.detailsBelow),
      ),
    );
    final actions = TableActions(ref, context);
    void update(AppSettings Function(AppSettings s) change) =>
        ref.read(settingsProvider.notifier).update(change);
    Widget button(IconData icon, String tooltip, VoidCallback onPressed) =>
        IconButton(
          tooltip: tooltip,
          onPressed: targets.isEmpty ? null : onPressed,
          icon: Icon(icon),
        );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f11): () =>
            update((s) => s.copyWith(tableFilters: !filters)),
        const SingleActivator(LogicalKeyboardKey.f12): () =>
            update((s) => s.copyWith(tableDetails: !details)),
      },
      child: Row(
        crossAxisAlignment: .stretch,
        children: [
          MotionSize(
            duration: Motion.toggle * 2,
            alignment: Alignment.centerLeft,
            child: filters
                ? Row(
                    crossAxisAlignment: .stretch,
                    children: [
                      Material(
                        color: colors.surface,
                        child: const SizedBox(
                          width: 232,
                          child: FilterSidebar(),
                        ),
                      ),
                      VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: colors.line,
                      ),
                    ],
                  )
                : const SizedBox(height: double.infinity),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final besideFits =
                    constraints.maxWidth - _besideDetails - 1 >=
                    _narrowestTable;
                final below = detailsBelow || !besideFits;
                Widget panel(Widget Function(ItemId focused) child) =>
                    MotionSize(
                      duration: Motion.toggle * 2,
                      alignment: below
                          ? Alignment.topCenter
                          : Alignment.centerLeft,
                      child: details && focused != null
                          ? child(focused)
                          : below
                          ? const SizedBox(width: double.infinity)
                          : const SizedBox(height: double.infinity),
                    );
                final table = Expanded(child: TransferTable(scope: scope));
                return Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    // The filters beside the table take the quick filters'
                    // place.
                    for (final part in header)
                      if (part is! QuickFilters) part,
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 0, 12, 6),
                      child: Row(
                        spacing: 2,
                        children: [
                          button(
                            Symbols.play_arrow_rounded,
                            '${strings.actionResume} (F3)',
                            actions.start,
                          ),
                          button(
                            Symbols.pause_rounded,
                            '${strings.actionPause} (F4)',
                            actions.pause,
                          ),
                          button(
                            Symbols.playlist_remove_rounded,
                            '${strings.actionRemoveFromList} (Del)',
                            actions.removeFromList,
                          ),
                          const SizedBox(width: 8),
                          button(
                            Symbols.arrow_upward_rounded,
                            '${strings.queueUp} (Ctrl+1)',
                            () => actions.queue(.up),
                          ),
                          button(
                            Symbols.arrow_downward_rounded,
                            '${strings.queueDown} (Ctrl+2)',
                            () => actions.queue(.down),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: '${strings.filtersPanel} (F11)',
                            isSelected: filters,
                            onPressed: () => update(
                              (s) => s.copyWith(tableFilters: !filters),
                            ),
                            icon: const Icon(Symbols.left_panel_open_rounded),
                          ),
                          IconButton(
                            tooltip: '${strings.detailsPanel} (F12)',
                            isSelected: details,
                            onPressed: () => update(
                              (s) => s.copyWith(tableDetails: !details),
                            ),
                            icon: Icon(
                              below
                                  ? Symbols.bottom_panel_open_rounded
                                  : Symbols.right_panel_open_rounded,
                            ),
                          ),
                          IconButton(
                            tooltip: below
                                ? strings.detailsRightTip
                                : strings.detailsBelowTip,
                            onPressed: besideFits
                                ? () => update(
                                    (s) => s.copyWith(
                                      detailsBelow: !below,
                                      tableDetails: true,
                                    ),
                                  )
                                : null,
                            icon: Icon(
                              below
                                  ? Symbols.vertical_split_rounded
                                  : Symbols.horizontal_split_rounded,
                            ),
                          ),
                          const SizedBox(width: 6),
                          ColumnsButton(
                            compact: constraints.maxWidth < _labelledToolbar,
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, thickness: 1, color: colors.line),
                    if (below)
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, area) => Column(
                            crossAxisAlignment: .stretch,
                            children: [
                              table,
                              panel(
                                (focused) => Column(
                                  children: [
                                    Divider(
                                      height: 1,
                                      thickness: 1,
                                      color: colors.line,
                                    ),
                                    SizedBox(
                                      height:
                                          (area.maxHeight - 1 - _shortestTable)
                                              .clamp(
                                                _lowestDetails,
                                                _belowDetails,
                                              ),
                                      child: DetailsPage(
                                        key: ValueKey(focused),
                                        id: focused,
                                        embedded: true,
                                        dense: true,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      Expanded(
                        child: Row(
                          crossAxisAlignment: .stretch,
                          children: [
                            table,
                            panel(
                              (focused) => Row(
                                crossAxisAlignment: .stretch,
                                children: [
                                  VerticalDivider(
                                    width: 1,
                                    thickness: 1,
                                    color: colors.line,
                                  ),
                                  SizedBox(
                                    width: _besideDetails,
                                    child: DetailsPage(
                                      key: ValueKey(focused),
                                      id: focused,
                                      embedded: true,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Switches the desktop transfer screen between the list and the table.
class _ViewToggle extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final view = ref.watch(settingsProvider.select((s) => s.transfersView));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: SegmentedButton<TransfersView>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(
            value: .list,
            icon: const Icon(Symbols.view_agenda_rounded),
            label: Text(strings.viewList),
          ),
          ButtonSegment(
            value: .table,
            icon: const Icon(Symbols.table_rows_rounded),
            label: Text(strings.viewTable),
          ),
        ],
        selected: {view},
        onSelectionChanged: (value) => ref
            .read(settingsProvider.notifier)
            .update((s) => s.copyWith(transfersView: value.single)),
      ),
    );
  }
}

class _NoFocus extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return ColoredBox(
      color: colors.bg,
      child: Center(
        child: Icon(Symbols.swap_vert_rounded, size: 64, color: colors.line2),
      ),
    );
  }
}

/// The server's speeds, free space, active items and limit, with the
/// actions for the whole server.
class _ServerSummary extends ConsumerWidget {
  const new({required this.profile});

  final ServerProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final session = ref.watch(sessionProvider(profile.id));
    final stats = session.stats;
    final capabilities = session.info?.capabilities ?? const {};
    final active = session.items.values.where(isActive).length;
    final notifier = ref.read(sessionProvider(profile.id).notifier);
    Future<void> run(ClientCommand command) async {
      try {
        await notifier.execute(command);
      } on Object {
        // The session shows a failed connection by itself.
      }
    }

    final alternative = stats.alternativeSpeed ?? false;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.phoneMargin,
        0,
        Spacing.phoneMargin,
        12,
      ),
      child: Column(
        crossAxisAlignment: .start,
        spacing: 12,
        children: [
          Wrap(
            spacing: 16,
            children: [
              SpeedFigure(
                rate: stats.downloadRate,
                direction: .down,
                style: text.displaySmall!,
              ),
              if (stats.downloadsState == null)
                SpeedFigure(
                  rate: stats.uploadRate,
                  direction: .up,
                  style: text.displaySmall!,
                ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (stats.freeBytes case final free?)
                Chip(
                  avatar: const Icon(Symbols.hard_drive_rounded),
                  label: Text(strings.freeSpace(formats.bytes(free))),
                  visualDensity: .compact,
                ),
              Chip(
                avatar: const Icon(Symbols.bolt_rounded),
                label: Text(
                  '${strings.activeOf(active, session.items.length)} '
                  '${strings.sectionActive.toLowerCase()}',
                ),
                visualDensity: .compact,
              ),
              if (stats.uploadLimit case final limit?)
                Chip(
                  label: Text('${strings.limitUp} ${formats.speed(limit)}'),
                  visualDensity: .compact,
                ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              if (capabilities.contains(Capability.globalStartStop)) ...[
                _ServerAction(
                  icon: Symbols.play_arrow_rounded,
                  label: strings.startAll,
                  onTap: () => unawaited(run(const ControlDownloads(.start))),
                ),
                _ServerAction(
                  icon: Symbols.pause_rounded,
                  label: strings.stopAll,
                  onTap: () => unawaited(run(const ControlDownloads(.stop))),
                ),
              ],
              if (capabilities.contains(Capability.alternativeSpeed))
                _ServerAction(
                  turtle: true,
                  selected: alternative,
                  label: strings.turtleMode,
                  onTap: () => unawaited(
                    run(SetAlternativeSpeed(enabled: !alternative)),
                  ),
                ),
              if (capabilities.contains(Capability.serverSettings))
                _ServerAction(
                  icon: Symbols.tune_rounded,
                  label: strings.serverSettings,
                  onTap: () => context.go('/servers/${profile.id}/settings'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ServerAction extends StatelessWidget {
  const new({
    required this.label,
    required this.onTap,
    this.icon,
    this.turtle = false,
    this.selected = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool turtle;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final color = selected ? colors.onAccent : colors.accentText;
    return Expanded(
      child: Material(
        color: selected ? colors.accent : colors.accentSoft,
        borderRadius: BorderRadius.circular(Radii.button),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.button),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Column(
              spacing: 4,
              children: [
                if (turtle)
                  TurtleIcon(color: color)
                else
                  Icon(icon, color: color),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: .center,
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: color, fontWeight: .w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The bar that replaces the title while items are selected.
class _SelectionBar extends ConsumerWidget implements PreferredSizeWidget {
  const new({required this.selection, required this.scope});

  final Set<ItemId> selection;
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

class _SelectionSummary extends ConsumerWidget {
  const new({required this.selection});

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
class _SelectionActions extends ConsumerWidget {
  const new({required this.selection});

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
    void explain(String reason) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(reason)));
    Widget action(
      IconData icon,
      String label,
      VoidCallback onTap, {
      String? unavailable,
    }) => Expanded(
      child: InkWell(
        onTap: unavailable == null ? onTap : () => explain(unavailable),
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
                strings.actionResume,
                () => unawaited(actions.start(ids)),
                unavailable: allRunning ? strings.allRunningReason : null,
              ),
              action(
                Symbols.pause_rounded,
                strings.actionPause,
                () => unawaited(actions.pause(ids)),
                unavailable: allStopped ? strings.allStoppedReason : null,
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
              tile(
                Symbols.fast_forward_rounded,
                strings.actionForceStart,
                strings.actionForceStartHint,
                actions.can(ids, .forceStart)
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
