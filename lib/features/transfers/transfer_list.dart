import 'dart:async';

import 'package:animations/animations.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/details/details_page.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/arrival_glow.dart';
import 'package:peercat/features/transfers/filter_sheet.dart';
import 'package:peercat/features/transfers/item_actions.dart';
import 'package:peercat/features/transfers/item_row.dart';
import 'package:peercat/features/transfers/row_slots.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The item whose details the desktop panel shows.
final focusedItemProvider = NotifierProvider<FocusedItemNotifier, ItemId?>(
  FocusedItemNotifier.new,
);

/// Chooses the item of the desktop details panel.
class FocusedItemNotifier extends Notifier<ItemId?> {
  @override
  ItemId? build() {
    // An item that leaves the list, as a started package of JDownloader's
    // link grabber does, leaves the panel without a focus.
    ref.listen(allSessionsProvider, (_, sessions) {
      final focused = state;
      if (focused == null) return;
      final known = sessions.any(
        (entry) =>
            entry.$1.id == focused.serverId &&
            entry.$2.items.containsKey(focused.nativeId),
      );
      if (!known) state = null;
    });
    return null;
  }

  /// The item shown, if any.
  ItemId? get focused => state;

  /// Shows an item's details, or none.
  set focused(ItemId? id) => state = id;
}

/// The search field with the filter button and its count.
class SearchRow extends ConsumerStatefulWidget {
  /// Creates the row.
  ///
  /// [hint] the field's hint.
  const new({required this.hint, super.key});

  /// The field's hint.
  final String hint;

  @override
  ConsumerState<SearchRow> createState() => _SearchRowState();
}

class _SearchRowState extends ConsumerState<SearchRow> {
  late final _controller = TextEditingController(
    text: ref.read(transferFilterProvider).search,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final count = ref.watch(transferFilterProvider.select((f) => f.count));
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.phoneMargin,
        4,
        Spacing.phoneMargin,
        8,
      ),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              onChanged: ref.read(transferFilterProvider.notifier).search,
              decoration: InputDecoration(
                hintText: widget.hint,
                filled: true,
                fillColor: colors.sunk,
                border: _none,
                enabledBorder: _none,
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Radii.field),
                  borderSide: BorderSide(color: colors.accent, width: 1.5),
                ),
                prefixIcon: const Icon(Symbols.search_rounded),
                suffixIcon: ListenableBuilder(
                  listenable: _controller,
                  builder: (context, _) => _controller.text.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(
                          tooltip: strings.clear,
                          onPressed: () {
                            _controller.clear();
                            ref
                                .read(transferFilterProvider.notifier)
                                .search('');
                          },
                          icon: const Icon(Symbols.close_rounded),
                        ),
                ),
              ),
            ),
          ),
          Badge(
            isLabelVisible: count > 0,
            label: Text('$count'),
            backgroundColor: colors.accent,
            textColor: colors.onAccent,
            child: IconButton.filledTonal(
              tooltip: strings.filters,
              style: IconButton.styleFrom(
                backgroundColor: colors.sunk,
                minimumSize: const Size(52, 52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Radii.field),
                ),
              ),
              onPressed: () => unawaited(showFilterSheet(context)),
              icon: const Icon(Symbols.tune_rounded),
            ),
          ),
        ],
      ),
    );
  }

  static const _none = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(Radii.field)),
    borderSide: BorderSide.none,
  );
}

/// The row of quick filters under the search: server pills with their
/// state, or the filters that are on, each with a cross.
class QuickFilters extends ConsumerWidget {
  /// Creates the row.
  ///
  /// [scope] the server of the list, or null for all servers.
  const new({this.scope, super.key});

  /// The server of the list, or null for all servers.
  final String? scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final filter = ref.watch(transferFilterProvider);
    final notifier = ref.read(transferFilterProvider.notifier);
    final chips = <Widget>[];
    if (filter.count > 0) {
      for (final state in filter.states) {
        chips.add(
          _RemovableChip(
            label: stateFilterName(strings, state),
            onRemove: () => notifier.toggleState(state),
          ),
        );
      }
      for (final label in filter.labels) {
        chips.add(
          _RemovableChip(
            icon: Symbols.sell_rounded,
            label: label.isEmpty ? strings.noLabel : label,
            onRemove: () => notifier.toggleLabel(label),
          ),
        );
      }
      for (final host in filter.hosts) {
        chips.add(
          _RemovableChip(
            label: host,
            onRemove: () => notifier.toggleHost(host),
          ),
        );
      }
      for (final kind in filter.kinds) {
        chips.add(
          _RemovableChip(
            label: kind == .torrent ? strings.kindTorrent : strings.kindHosting,
            onRemove: () => notifier.toggleKind(kind),
          ),
        );
      }
      if (filter.folders.isNotEmpty) {
        chips.add(
          _RemovableChip(
            icon: Symbols.folder_rounded,
            label: '${filter.folders.length}',
            onRemove: () {
              filter.folders.forEach(notifier.toggleFolder);
            },
          ),
        );
      }
      if (filter.servers.isNotEmpty && scope == null) {
        final names = [
          for (final profile in ref.watch(profilesProvider))
            if (filter.servers.contains(profile.id)) profile.name,
        ];
        chips.add(
          _RemovableChip(
            label: names.join(', '),
            onRemove: () {
              filter.servers.forEach(notifier.toggleServer);
            },
          ),
        );
      }
    } else if (scope == null) {
      chips.addAll(_serverPills(context, ref, filter));
    }
    if (chips.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: .horizontal,
        padding: const EdgeInsets.fromLTRB(Spacing.phoneMargin, 0, 8, 8),
        children: [
          for (final chip in chips)
            Padding(padding: const EdgeInsets.only(right: 8), child: chip),
        ],
      ),
    );
  }

  List<Widget> _serverPills(
    BuildContext context,
    WidgetRef ref,
    TransferFilter filter,
  ) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final sessions = ref.watch(allSessionsProvider);
    if (sessions.length < 2) return const [];
    final total = sessions.fold(0, (sum, s) => sum + s.$2.items.length);
    return [
      FilterChip(
        selected: true,
        showCheckmark: true,
        label: Text('${strings.allItems}  $total'),
        onSelected: (_) {},
      ),
      for (final (profile, session) in sessions)
        FilterChip(
          avatar: Monogram(profile),
          label: Row(
            mainAxisSize: .min,
            spacing: 6,
            children: [
              Text('${profile.name}  ${session.items.length}'),
              if (session.stats.alternativeSpeed ?? false)
                TurtleIcon(size: 16, color: colors.attnText)
              else if (session.isConnected)
                Icon(
                  Symbols.check_circle_rounded,
                  size: 16,
                  fill: 1,
                  color: colors.good,
                )
              else
                Icon(Symbols.cloud_off_rounded, size: 16, color: colors.bad),
            ],
          ),
          onSelected: (_) => ref
              .read(transferFilterProvider.notifier)
              .toggleServer(profile.id),
        ),
    ];
  }
}

class _RemovableChip extends StatelessWidget {
  const new({required this.label, required this.onRemove, this.icon});

  final String label;
  final VoidCallback onRemove;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => InputChip(
    selected: true,
    showCheckmark: false,
    avatar: icon == null ? null : Icon(icon),
    label: Text(label),
    onDeleted: onRemove,
    onPressed: onRemove,
    deleteIcon: const Icon(Symbols.close_rounded, size: 18),
  );
}

/// The name of a state filter.
///
/// [strings] the texts of the user's language.
/// [state] the filter.
String stateFilterName(AppLocalizations strings, StateFilter state) =>
    switch (state) {
      .active => strings.filterActive,
      .downloading => strings.filterDownloading,
      .seeding => strings.filterSeeding,
      .finished => strings.filterFinished,
      .stopped => strings.filterStopped,
      .queued => strings.filterQueued,
      .collected => strings.filterCollected,
      .verifying => strings.filterVerifying,
      .waiting => strings.filterWaiting,
      .errors => strings.filterErrors,
    };

/// The items of one server, or of all servers for null, as a lazy list with
/// fixed row heights.
class TransferList extends ConsumerStatefulWidget {
  /// Creates the list.
  ///
  /// [scope] the server, or null for all servers.
  const new({this.scope, super.key});

  /// The server, or null for all servers.
  final String? scope;

  @override
  ConsumerState<TransferList> createState() => _TransferListState();
}

class _TransferListState extends ConsumerState<TransferList>
    with TickerProviderStateMixin, RowSlots {
  @override
  Widget build(BuildContext context) {
    followRows();
    final scope = widget.scope;
    final listing = ref.watch(listingProvider(scope));
    final density = ref.watch(settingsProvider.select((s) => s.density));
    final selection = ref.watch(selectionProvider);
    final removals = ref.watch(pendingRemovalsProvider);
    final focused = ref.watch(focusedItemProvider);
    final servers = ref.watch(profilesProvider.select((p) => p.length));
    final desktop = AppLayout.of(context).isDesktop;
    final rows = listing.rows;
    if (rows.isEmpty) return _EmptyList(scope: scope, total: listing.total);
    final extent = rowExtent(density);
    return CustomScrollView(
      slivers: [
        SliverVariedExtentList.builder(
          itemCount: rows.length,
          itemExtentBuilder: (index, _) => index >= rows.length
              ? extent + 1
              : switch (rows[index]) {
                  ListingGroup() => 40,
                  final ItemId id => (extent + 1) * heightOf(id),
                  _ => extent + 1,
                },
          itemBuilder: (context, index) => switch (rows[index]) {
            final ListingGroup group => _GroupHeading(group),
            final ItemId id => slotted(
              id,
              extent + 1,
              _ListRow(
                key: ValueKey(id),
                id: id,
                scope: scope,
                density: density,
                showServer: scope == null && servers > 1,
                selected: selection.contains(id) || (desktop && focused == id),
                selecting: selection.isNotEmpty,
                removalAt: removals[id],
                desktop: desktop,
              ),
            ),
            _ => const SizedBox.shrink(),
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 80)),
      ],
    );
  }
}

class _ListRow extends ConsumerWidget {
  const new({
    required this.id,
    required this.scope,
    required this.density,
    required this.showServer,
    required this.selected,
    required this.selecting,
    required this.removalAt,
    required this.desktop,
    super.key,
  });

  final ItemId id;
  final String? scope;
  final Density density;
  final bool showServer;
  final bool selected;
  final bool selecting;
  final DateTime? removalAt;
  final bool desktop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PeercatColors.of(context);
    final selection = ref.read(selectionProvider.notifier);
    Widget row(VoidCallback? open) => Column(
      children: [
        ArrivalGlow(
          id: id,
          child: ItemRow(
            id,
            density: density,
            showServer: showServer,
            selected: selected,
            selecting: selecting,
            removalAt: removalAt,
            onTap: () {
              final keys = HardwareKeyboard.instance;
              if (selecting || keys.isControlPressed) {
                selection.toggle(id);
              } else if (keys.isShiftPressed && desktop) {
                _selectRange(ref);
              } else if (desktop) {
                ref.read(focusedItemProvider.notifier).focused = id;
              } else {
                open?.call();
              }
            },
            onLongPress: () => selection.toggle(id),
          ),
        ),
        Divider(height: 1, thickness: 1, color: colors.line),
      ],
    );
    final listed = ref.watch(
      sessionProvider(id.serverId)
          .select((s) => s.items.containsKey(id.nativeId)),
    );
    if (desktop || removalAt != null || !listed) return row(null);
    return _Swipe(
      id: id,
      child: OpenContainer<void>(
        tappable: false,
        closedElevation: 0,
        openElevation: 0,
        closedColor: colors.surface,
        openColor: colors.bg,
        middleColor: colors.surface,
        closedShape: const RoundedRectangleBorder(),
        transitionDuration: motion(context, Motion.sheetIn),
        // Above the navigation, as details are a task of their own.
        useRootNavigator: true,
        closedBuilder: (context, open) => row(open),
        openBuilder: (context, _) => DetailsPage(id: id),
      ),
    );
  }

  void _selectRange(WidgetRef ref) {
    final focused = ref.read(focusedItemProvider);
    final ids = ref.read(listingProvider(scope)).ids.toList();
    final from = ids.indexOf(focused ?? id);
    final to = ids.indexOf(id);
    if (from < 0 || to < 0) return;
    ref
        .read(selectionProvider.notifier)
        .set(ids.sublist(from < to ? from : to, (from < to ? to : from) + 1));
  }
}

/// Swiping right pauses, resumes or starts a package waiting for a start;
/// swiping left removes from the list with undo. The row springs back
/// either way.
class _Swipe extends ConsumerWidget {
  const new({required this.id, required this.child});

  final ItemId id;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final state = ref.watch(
      sessionProvider(id.serverId).select((s) => s.items[id.nativeId]?.state),
    );
    final running = state != null && isRunning(state);
    final waiting = state == .collected;
    Widget side(
      Color background,
      Color foreground,
      IconData icon,
      String label,
      Alignment alignment,
    ) => ColoredBox(
      color: background,
      child: Align(
        alignment: alignment,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            mainAxisSize: .min,
            spacing: 8,
            children: [
              Icon(icon, color: foreground),
              Text(
                label,
                style: Theme.of(context).textTheme.labelLarge!
                    .copyWith(color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
    return Dismissible(
      key: ValueKey(('swipe', id)),
      background: side(
        colors.accent,
        colors.onAccent,
        running ? Symbols.pause_rounded : Symbols.play_arrow_rounded,
        running
            ? strings.swipePause
            : waiting
            ? strings.start
            : strings.swipeResume,
        Alignment.centerLeft,
      ),
      secondaryBackground: side(
        colors.badSoft,
        colors.badText,
        Symbols.playlist_remove_rounded,
        strings.swipeRemove,
        Alignment.centerRight,
      ),
      confirmDismiss: (direction) async {
        final actions = ItemActions(ref, context);
        if (direction == .startToEnd) {
          unawaited(running ? actions.pause([id]) : actions.start([id]));
        } else {
          actions.removeFromList([id]);
        }
        return false;
      },
      child: child,
    );
  }
}

class _GroupHeading extends ConsumerWidget {
  const new(this.group);

  final ListingGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final profile = group.server == null
        ? null
        : ref.watch(
            profilesProvider.select(
              (p) => p.firstWhereOrNull((p) => p.id == group.server),
            ),
          );
    final stats = group.server == null
        ? null
        : ref.watch(sessionProvider(group.server!).select((s) => s.stats));
    final formats = Formats.of(context);
    return Container(
      color: colors.raise,
      padding: const EdgeInsets.symmetric(horizontal: Spacing.phoneMargin),
      child: Row(
        spacing: 8,
        children: [
          if (profile != null)
            Monogram(profile)
          else
            Icon(
              group.label!.isEmpty
                  ? Symbols.label_off_rounded
                  : Symbols.sell_rounded,
              size: 18,
              color: colors.ink2,
            ),
          Text(
            profile?.name ??
                (group.label!.isEmpty ? strings.noLabel : group.label!),
            style: text.titleSmall,
          ),
          Text(
            '· ${group.count}',
            style: text.bodySmall!.copyWith(color: colors.muted),
          ),
          const Spacer(),
          if (stats != null)
            Text(
              '↓${formats.megabytes(stats.downloadRate)} · '
              '↑${formats.speed(stats.uploadRate)}',
              style: text.bodySmall!.copyWith(color: colors.muted),
            ),
        ],
      ),
    );
  }
}

class _EmptyList extends ConsumerWidget {
  const new({required this.scope, required this.total});

  final String? scope;
  final int total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final filter = ref.watch(transferFilterProvider);
    final searching = filter.search.trim().isNotEmpty;
    final filtered = filter.count > 0 || searching;
    final searchOnly = ref.watch(
      allSessionsProvider.select(
        (sessions) => [
          for (final (profile, session) in sessions)
            if (scope == null || profile.id == scope)
              for (final item in session.items.values)
                if (TransferFilter(search: filter.search).matches(item))
                  item.id,
        ].length,
      ),
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: .min,
            spacing: 12,
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: colors.sunk,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  filtered
                      ? Symbols.filter_alt_off_rounded
                      : Symbols.inbox_rounded,
                  size: 44,
                  color: colors.ink2,
                ),
              ),
              Text(
                filtered ? strings.emptyFiltersTitle : strings.emptyList,
                textAlign: .center,
                style: text.headlineSmall,
              ),
              Text(
                !filtered
                    ? strings.emptyListBody
                    : searching
                    ? strings.emptyFiltersBody(searchOnly)
                    : strings.emptyFiltersHidden(total),
                textAlign: .center,
                style: text.bodyMedium!.copyWith(color: colors.ink2),
              ),
              if (filtered && filter.count > 0)
                FilledButton.icon(
                  onPressed: ref.read(transferFilterProvider.notifier).clear,
                  icon: const Icon(Symbols.filter_alt_off_rounded),
                  label: Text(
                    searching
                        ? strings.clearFiltersKeepSearch
                        : strings.clearFilters,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
