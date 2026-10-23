import 'dart:async';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/app/widgets/state_glyph.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/details/details_actions.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_actions.dart';
import 'package:peercat/features/transfers/item_presentation.dart';
import 'package:peercat/features/transfers/transfer_list.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';

// A column narrower than this shows nothing useful.
const _narrowest = 48.0;

/// The width a column starts with; the name column also takes what the
/// others leave.
double _widthOf(TableColumn column) => switch (column) {
  .name => 280,
  .server => 120,
  .size => 84,
  .progress => 130,
  .state => 180,
  .seeds || .peers || .ratio || .queue => 68,
  .downloadSpeed || .uploadSpeed => 100,
  .eta => 92,
  .added => 136,
  .labels => 140,
  .folder => 220,
  .tracker => 170,
};

SortKey? _sortOf(TableColumn column) => switch (column) {
  .name => .name,
  .size => .size,
  .progress => .progress,
  .state => .attention,
  .downloadSpeed => .downloadSpeed,
  .uploadSpeed => .uploadSpeed,
  .eta => .eta,
  .ratio => .ratio,
  .added => .added,
  .queue => .queue,
  _ => null,
};

/// The title of a column.
///
/// [strings] the texts of the user's language.
/// [column] the column.
String columnTitle(AppLocalizations strings, TableColumn column) =>
    switch (column) {
      .name => strings.columnName,
      .server => strings.columnServer,
      .size => strings.columnSize,
      .progress => strings.columnDone,
      .state => strings.columnState,
      .seeds => strings.columnSeeds,
      .peers => strings.columnPeers,
      .downloadSpeed => strings.columnDownload,
      .uploadSpeed => strings.columnUpload,
      .eta => strings.columnLeft,
      .ratio => strings.columnRatio,
      .added => strings.columnAdded,
      .queue => strings.columnQueue,
      .labels => strings.factLabels,
      .folder => strings.columnFolder,
      .tracker => strings.columnTracker,
    };

/// The items the table acts on: the selection, or the focused item alone.
final tableTargetsProvider = Provider<List<ItemId>>((ref) {
  final selection = ref.watch(selectionProvider);
  final focused = ref.watch(focusedItemProvider);
  return selection.isNotEmpty ? [...selection] : [?focused];
});

/// The transfers as a dense table: columns to choose and sort by,
/// selection by click, Ctrl and Shift, keys and a context menu.
class TransferTable extends ConsumerStatefulWidget {
  /// Creates the table.
  ///
  /// [scope] the server whose items are shown, or null for all.
  const new({this.scope, super.key});

  /// The server whose items are shown, or null for all.
  final String? scope;

  @override
  ConsumerState<TransferTable> createState() => _TransferTableState();
}

class _TransferTableState extends ConsumerState<TransferTable> {
  final _horizontal = ScrollController();
  final _vertical = ScrollController();
  final _menu = MenuController();
  final _focus = FocusNode(debugLabel: 'transfer table');
  ItemId? _anchor;
  (ItemId, Timer)? _lastClick;
  // Widths while a column's edge is dragged; stored once it is let go.
  final _resizing = <TableColumn, double>{};

  @override
  void dispose() {
    _lastClick?.$2.cancel();
    _horizontal.dispose();
    _vertical.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<ItemId> get _ids => ref.read(listingProvider(widget.scope)).ids.toList();

  void _click(ItemId id) {
    // A second click on the same row opens its file, as in file managers; a
    // double-tap recogniser would hold every single click back instead. A
    // timer, not the wall clock, ends the wait, so it keeps the app's time.
    final last = _lastClick;
    last?.$2.cancel();
    _lastClick = null;
    if (last?.$1 == id) {
      final actions = ItemActions(ref, context);
      final items = actions.itemsOf([id]);
      if (items case [final item] when actions.localTarget(item) != null) {
        unawaited(actions.openLocal(item));
      }
      return;
    }
    _lastClick = (id, Timer(kDoubleTapTimeout, () => _lastClick = null));
    final keys = HardwareKeyboard.instance;
    final selection = ref.read(selectionProvider.notifier);
    final focused = ref.read(focusedItemProvider.notifier);
    final current = ref.read(tableTargetsProvider);
    if (keys.isShiftPressed && _anchor != null) {
      final ids = _ids;
      final from = ids.indexOf(_anchor!);
      final to = ids.indexOf(id);
      if (from >= 0 && to >= 0) {
        selection.set(ids.sublist(min(from, to), max(from, to) + 1));
      }
    } else if (keys.isControlPressed) {
      final next = {...current};
      if (!next.remove(id)) next.add(id);
      selection.set(next);
      _anchor = id;
    } else {
      selection.clear();
      _anchor = id;
    }
    focused.focused = id;
    _focus.requestFocus();
  }

  void _move(int step) {
    final ids = _ids;
    if (ids.isEmpty) return;
    final index = ids.indexOf(ref.read(focusedItemProvider) ?? ids.first);
    final next = ids[(index + step).clamp(0, ids.length - 1)];
    if (HardwareKeyboard.instance.isShiftPressed && _anchor != null) {
      final from = ids.indexOf(_anchor!);
      final to = ids.indexOf(next);
      ref
          .read(selectionProvider.notifier)
          .set(ids.sublist(min(from, to), max(from, to) + 1));
    } else {
      ref.read(selectionProvider.notifier).clear();
      _anchor = next;
    }
    ref.read(focusedItemProvider.notifier).focused = next;
    final offset = ids.indexOf(next) * Sizes.tableRow;
    if (_vertical.hasClients &&
        (offset < _vertical.offset ||
            offset + Sizes.tableRow >
                _vertical.offset + _vertical.position.viewportDimension)) {
      _vertical.jumpTo(
        (offset - _vertical.position.viewportDimension / 2).clamp(
          0,
          _vertical.position.maxScrollExtent,
        ),
      );
    }
  }

  void _openMenu(ItemId id, Offset global) {
    if (!ref.read(tableTargetsProvider).contains(id)) {
      ref.read(selectionProvider.notifier).clear();
      ref.read(focusedItemProvider.notifier).focused = id;
      _anchor = id;
    }
    final box = context.findRenderObject()! as RenderBox;
    _menu.open(position: box.globalToLocal(global));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final listing = ref.watch(listingProvider(widget.scope));
    final (columns, sort, descending, widths) = ref.watch(
      settingsProvider.select(
        (s) => (s.tableColumns, s.sort, s.descending, s.tableWidths),
      ),
    );
    double setWidth(TableColumn c) => _resizing[c] ?? widths[c] ?? _widthOf(c);
    final ids = listing.ids.toList();
    final targets = ref.watch(tableTargetsProvider).toSet();
    final actions = TableActions(ref, context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown, shift: true): () =>
            _move(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp, shift: true): () =>
            _move(-1),
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): () =>
            ref.read(selectionProvider.notifier).set(ids),
        for (final (activator, action) in actions.shortcuts) activator: action,
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        child: MenuAnchor(
          controller: _menu,
          menuChildren: actions.menu(),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final fixed = columns
                  .where((c) => c != .name)
                  .fold<double>(0, (sum, c) => sum + setWidth(c));
              final space = constraints.maxWidth - fixed - 16;
              // Read at each call, so that drag updates arriving within one
              // frame add up.
              double widthOf(TableColumn c) =>
                  c == .name ? max(setWidth(.name), space) : setWidth(c);
              final total = fixed + widthOf(.name) + 16;
              return Scrollbar(
                controller: _horizontal,
                child: SingleChildScrollView(
                  controller: _horizontal,
                  scrollDirection: .horizontal,
                  child: SizedBox(
                    width: total,
                    child: Column(
                      children: [
                        _Header(
                          columns: columns,
                          widthOf: widthOf,
                          sort: sort,
                          descending: descending,
                          onResize: (column, delta) => setState(
                            () => _resizing[column] = max(
                              _narrowest,
                              widthOf(column) + delta,
                            ),
                          ),
                          onResized: (column) {
                            final dragged = _resizing.remove(column);
                            if (dragged == null) return;
                            // The name fills the space the others leave, and
                            // that space is this window's; a name no wider
                            // than it can only lower the width it keeps.
                            final width = column == .name && dragged <= space
                                ? min(dragged, setWidth(.name))
                                : dragged;
                            ref
                                .read(settingsProvider.notifier)
                                .update(
                                  (s) => s.copyWith(
                                    tableWidths: {
                                      ...s.tableWidths,
                                      column: width,
                                    },
                                  ),
                                );
                          },
                        ),
                        Divider(height: 1, thickness: 1, color: colors.line),
                        Expanded(
                          child: ids.isEmpty
                              ? Center(
                                  child: Text(
                                    listing.total == 0
                                        ? strings.emptyListBody
                                        : strings.noMatches,
                                    style: TextStyle(color: colors.muted),
                                  ),
                                )
                              : Scrollbar(
                                  controller: _vertical,
                                  child: ListView.builder(
                                    controller: _vertical,
                                    itemExtent: Sizes.tableRow,
                                    itemCount: ids.length,
                                    itemBuilder: (context, index) => _Row(
                                      id: ids[index],
                                      columns: columns,
                                      widthOf: widthOf,
                                      selected: targets.contains(ids[index]),
                                      onTap: () => _click(ids[index]),
                                      onMenu: (position) =>
                                          _openMenu(ids[index], position),
                                    ),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const new({
    required this.columns,
    required this.widthOf,
    required this.sort,
    required this.descending,
    required this.onResize,
    required this.onResized,
  });

  final List<TableColumn> columns;
  final double Function(TableColumn column) widthOf;
  final SortKey sort;
  final bool descending;
  final void Function(TableColumn column, double delta) onResize;
  final ValueChanged<TableColumn> onResized;

  static const _edge = 8.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final style = Theme.of(context).textTheme.labelMedium!
        .copyWith(color: colors.ink2);
    Widget title(TableColumn column) => InkWell(
      onTap: switch (_sortOf(column)) {
        final key? =>
          () => ref
              .read(settingsProvider.notifier)
              .update(
                (s) => s.copyWith(
                  sort: key,
                  descending: s.sort == key ? !s.descending : key != .name,
                ),
              ),
        null => null,
      },
      child: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Row(
          spacing: 2,
          children: [
            Flexible(
              child: Text(
                columnTitle(strings, column),
                maxLines: 1,
                overflow: .ellipsis,
                style: style,
              ),
            ),
            if (_sortOf(column) == sort)
              Icon(
                descending
                    ? Symbols.arrow_drop_down_rounded
                    : Symbols.arrow_drop_up_rounded,
                size: 18,
                color: colors.accent,
              ),
          ],
        ),
      ),
    );
    return Material(
      color: colors.surface,
      child: SizedBox(
        height: 30,
        child: Row(
          children: [
            const SizedBox(width: 8),
            for (final column in columns)
              SizedBox(
                width: widthOf(column),
                child: Row(
                  crossAxisAlignment: .stretch,
                  children: [
                    Expanded(child: _movable(ref, column, title(column))),
                    // The right edge sizes the column.
                    MouseRegion(
                      cursor: SystemMouseCursors.resizeColumn,
                      child: GestureDetector(
                        behavior: .opaque,
                        onHorizontalDragUpdate: (details) =>
                            onResize(column, details.delta.dx),
                        onHorizontalDragEnd: (_) => onResized(column),
                        child: SizedBox(
                          width: _edge,
                          child: Center(
                            child: Container(
                              width: 1,
                              height: 14,
                              color: colors.line2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  // Every column but the name, which stays first, moves when its title is
  // dragged onto another, taking that one's place: one dragged rightwards
  // lands after it, one dragged leftwards before it.
  Widget _movable(WidgetRef ref, TableColumn column, Widget title) {
    if (column == .name) return title;
    bool rightwards(TableColumn dragged) =>
        columns.indexOf(dragged) < columns.indexOf(column);
    return DragTarget<TableColumn>(
      onWillAcceptWithDetails: (details) => details.data != column,
      onAcceptWithDetails: (details) => ref
          .read(settingsProvider.notifier)
          .update(
            (s) => s.copyWith(
              tableColumns: [
                for (final c in s.tableColumns)
                  if (c == column)
                    ...rightwards(details.data)
                        ? [c, details.data]
                        : [details.data, c]
                  else if (c != details.data)
                    c,
              ],
            ),
          ),
      builder: (context, candidates, _) {
        final colors = PeercatColors.of(context);
        final mark = BorderSide(color: colors.accent, width: 2);
        return Draggable<TableColumn>(
          data: column,
          axis: Axis.horizontal,
          feedback: Material(
            color: colors.raise,
            elevation: 4,
            borderRadius: BorderRadius.circular(Radii.menuItem),
            child: SizedBox(width: widthOf(column), height: 30, child: title),
          ),
          childWhenDragging: Opacity(opacity: 0.4, child: title),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: switch (candidates.firstOrNull) {
                null => null,
                final TableColumn from when rightwards(from) => Border(
                  right: mark,
                ),
                _ => Border(left: mark),
              },
            ),
            child: title,
          ),
        );
      },
    );
  }
}

class _Row extends ConsumerWidget {
  const new({
    required this.id,
    required this.columns,
    required this.widthOf,
    required this.selected,
    required this.onTap,
    required this.onMenu,
  });

  final ItemId id;
  final List<TableColumn> columns;
  final double Function(TableColumn column) widthOf;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<Offset> onMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(
      sessionProvider(id.serverId).select((s) => s.items[id.nativeId]),
    );
    if (item == null) return const SizedBox.shrink();
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final formats = Formats.of(context);
    final now = ref.watch(clockProvider)();
    final relative = ref.watch(settingsProvider.select((s) => s.relativeDates));
    final profile = ref.watch(
      profilesProvider.select(
        (p) => p.firstWhereOrNull((p) => p.id == id.serverId),
      ),
    );
    final removing = ref.watch(
      pendingRemovalsProvider.select((r) => r.containsKey(id)),
    );
    final look = ItemPresentation.of(
      item,
      strings: strings,
      formats: formats,
      colors: colors,
      now: now,
      relativeDates: relative,
    );
    final text = Theme.of(context).textTheme.bodySmall!.copyWith(
      color: colors.ink,
      fontSize: 12.5,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final muted = text.copyWith(color: colors.ink2);
    final torrent = switch (item.extras) {
      final TorrentExtras extras => extras,
      _ => null,
    };
    Widget cell(TableColumn column) => switch (column) {
      .name => Row(
        spacing: 8,
        children: [
          StateGlyph(
            look.glyphState,
            size: 18,
            style: look.styleOf(colors),
            // The state column names the state, when it is shown.
            label: columns.contains(TableColumn.state)
                ? look.glyphLabel
                : look.glyphLabel ?? look.label,
          ),
          Expanded(
            child: Text(
              item.name,
              maxLines: 1,
              overflow: .ellipsis,
              style: text.copyWith(fontWeight: .w500),
            ),
          ),
        ],
      ),
      .server => Row(
        spacing: 6,
        children: [
          if (profile != null) ...[
            Monogram(profile, size: 15),
            Expanded(
              child: Text(
                profile.name,
                maxLines: 1,
                overflow: .ellipsis,
                style: text,
              ),
            ),
          ],
        ],
      ),
      .size => _right(
        item.sizeBytes == null ? '' : formats.bytes(item.sizeBytes!),
        text,
      ),
      // Nothing has downloaded before a start.
      .progress when item.state == .collected => const SizedBox.shrink(),
      .progress => Row(
        spacing: 8,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Radii.progress),
              child: LinearProgressIndicator(
                value: item.progress ?? 0,
                minHeight: 5,
                color: look.styleOf(colors).bar,
                backgroundColor: colors.sunk,
              ),
            ),
          ),
          SizedBox(
            width: 40,
            child: _right(
              item.progress == null ? '' : formats.percent(item.progress!),
              text,
            ),
          ),
        ],
      ),
      .state => Text(
        [
          look.label,
          look.lead,
          ?look.alert,
          if (look.checking)
            strings.linksChecking
          // A package waiting for a start has its size in its own column
          // and nothing else to tell.
          else if (item.state != .collected)
            look.details,
        ].where((part) => part.isNotEmpty).join(' · '),
        maxLines: 1,
        overflow: .ellipsis,
        style: text.copyWith(color: look.labelColor),
      ),
      .seeds => _right(
        torrent == null ? '' : '${torrent.peersSendingToUs}',
        muted,
      ),
      .peers => _right(
        torrent == null ? '' : '${torrent.peersGettingFromUs}',
        muted,
      ),
      .downloadSpeed => _right(
        item.downloadRate == 0 ? '' : formats.speed(item.downloadRate),
        text,
      ),
      .uploadSpeed => _right(
        item.uploadRate == 0 ? '' : formats.speed(item.uploadRate),
        text,
      ),
      .eta => _right(
        item.eta == null ? '' : formats.duration(item.eta!),
        muted,
      ),
      .ratio => _right(
        torrent?.ratio == null ? '' : formats.ratio(torrent!.ratio!),
        muted,
      ),
      .added => Text(
        item.addedAt == null
            ? ''
            : formats.moment(item.addedAt!, now, relative: relative),
        maxLines: 1,
        style: muted,
      ),
      .queue => _right(
        torrent == null ? '' : '${torrent.queuePosition + 1}',
        muted,
      ),
      .labels => Text(
        item.labels.join(', '),
        maxLines: 1,
        overflow: .ellipsis,
        style: muted,
      ),
      .folder => Text(
        item.savePath ?? '',
        maxLines: 1,
        overflow: .ellipsis,
        style: muted,
      ),
      .tracker => Text(
        hostsOf(item).join(', '),
        maxLines: 1,
        overflow: .ellipsis,
        style: muted,
      ),
    };
    return Opacity(
      opacity: removing ? 0.45 : 1,
      child: Material(
        color: selected ? colors.accentSoft : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onSecondaryTapDown: (details) => onMenu(details.globalPosition),
          child: Row(
            children: [
              const SizedBox(width: 8),
              for (final column in columns)
                SizedBox(
                  width: widthOf(column),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: cell(column),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _right(String value, TextStyle style) =>
      Text(value, textAlign: .end, maxLines: 1, overflow: .clip, style: style);
}

/// The commands of the table's selection, as menu entries with their keys
/// and as shortcuts, offered only where every chosen server can do them.
final class TableActions {
  /// Creates the actions.
  ///
  /// [ref] reads the selection and the sessions.
  /// [context] shows messages and dialogs.
  const new(this.ref, this.context);

  /// Reads the selection and the sessions.
  final WidgetRef ref;

  /// Shows messages and dialogs.
  final BuildContext context;

  ItemActions get _items => ItemActions(ref, context);

  List<ItemId> get _targets => ref.read(tableTargetsProvider);

  bool _can(Capability capability) {
    final targets = _targets;
    return targets.isNotEmpty && _items.can(targets, capability);
  }

  /// Starts the chosen items.
  ///
  /// [force] whether they skip the queue.
  void start({bool force = false}) {
    if (_can(force ? .forceStart : .startStop)) {
      unawaited(_items.start(_targets, force: force));
    }
  }

  /// Pauses the chosen items.
  void pause() {
    if (_can(.startStop)) unawaited(_items.pause(_targets));
  }

  /// Opens the file or folder of the one chosen item on this computer, or
  /// shows it in the file manager.
  ///
  /// [reveal] whether to show it in the file manager.
  void openLocal({bool reveal = false}) {
    final items = _items.itemsOf(_targets);
    if (items case [final item]) {
      unawaited(_items.openLocal(item, reveal: reveal));
    }
  }

  /// Moves the chosen items in their queues.
  ///
  /// [move] where to.
  void queue(QueueMove move) {
    if (_can(.queueMove)) unawaited(_items.moveInQueue(_targets, move));
  }

  void _reannounce() {
    if (_can(.reannounce)) {
      unawaited(_items.run(_targets, ReannounceItems.new));
    }
  }

  void _verify() {
    if (_can(.verify)) unawaited(_items.run(_targets, VerifyItems.new));
  }

  void _single(Capability capability, Future<void> Function(DownloadItem) act) {
    final items = _items.itemsOf(_targets);
    if (items.length == 1 && _can(capability)) unawaited(act(items.single));
  }

  void _labels() {
    final items = _items.itemsOf(_targets);
    if (items.isNotEmpty && _can(.labels)) {
      unawaited(DetailsActions(ref, context).labels(items));
    }
  }

  /// Removes the chosen items from the list, keeping their data.
  void removeFromList() {
    if (_can(.remove)) _items.removeFromList(_targets);
  }

  void _removeWithData() {
    if (_can(.removeWithData)) {
      unawaited(_items.remove(_targets, withData: true));
    }
  }

  List<DownloadItem> get _torrents => [
    for (final item in _items.itemsOf(_targets))
      if (item.extras is TorrentExtras) item,
  ];

  // One request per server for the links alone: the details of each torrent
  // would bring its files and push the open panel's out of the few the
  // client keeps.
  Future<void> _copyMagnets() async {
    final strings = AppLocalizations.of(context);
    final ids = [for (final item in _torrents) item.id];
    ClientFailure? failure;
    final found = await Future.wait([
      for (final MapEntry(key: server, value: group) in groupBy(
        ids,
        (id) => id.serverId,
      ).entries)
        ref
            .read(sessionProvider(server).notifier)
            .magnetLinks(group)
            .onError<ClientFailure>((error, _) {
              failure = error;
              return const {};
            }),
    ]);
    if (!context.mounted) return;
    final links = {for (final part in found) ...part};
    final copied = [for (final id in ids) ?links[id]];
    if (copied.isNotEmpty) {
      await _items.copy(
        copied.join('\n'),
        strings.magnetsCopied(copied.length),
      );
    } else if (failure case final failure?) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(failureText(strings, failure))));
    }
  }

  void _priority(TorrentPriority priority) {
    if (_can(.itemSpeedLimits)) {
      unawaited(
        _items.run(
          _targets,
          (ids) => SetTorrentOptions(ids, priority: priority),
        ),
      );
    }
  }

  /// Shows the chosen item's details below or beside the table.
  void properties() => ref
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(tableDetails: true));

  /// The keys of the commands.
  List<(ShortcutActivator, VoidCallback)> get shortcuts => [
    (const SingleActivator(LogicalKeyboardKey.enter), openLocal),
    (
      const SingleActivator(LogicalKeyboardKey.enter, control: true),
      () => openLocal(reveal: true),
    ),
    (const SingleActivator(LogicalKeyboardKey.enter, alt: true), properties),
    (const SingleActivator(LogicalKeyboardKey.f3), start),
    (
      const SingleActivator(LogicalKeyboardKey.f3, shift: true),
      () => start(force: true),
    ),
    (const SingleActivator(LogicalKeyboardKey.f4), pause),
    (
      const SingleActivator(LogicalKeyboardKey.keyR, control: true),
      _reannounce,
    ),
    (
      const SingleActivator(LogicalKeyboardKey.digit1, control: true),
      () => queue(.up),
    ),
    (
      const SingleActivator(LogicalKeyboardKey.digit2, control: true),
      () => queue(.down),
    ),
    (
      const SingleActivator(
        LogicalKeyboardKey.digit1,
        control: true,
        shift: true,
      ),
      () => queue(.top),
    ),
    (
      const SingleActivator(
        LogicalKeyboardKey.digit2,
        control: true,
        shift: true,
      ),
      () => queue(.bottom),
    ),
    (
      const SingleActivator(LogicalKeyboardKey.f6),
      () => _single(.setLocation, DetailsActions(ref, context).move),
    ),
    (const SingleActivator(LogicalKeyboardKey.f7), _labels),
    (
      const SingleActivator(LogicalKeyboardKey.f2),
      () => _single(.rename, DetailsActions(ref, context).rename),
    ),
    (const SingleActivator(LogicalKeyboardKey.delete), removeFromList),
    (
      const SingleActivator(LogicalKeyboardKey.delete, shift: true),
      _removeWithData,
    ),
  ];

  /// The context menu.
  List<Widget> menu() {
    final strings = AppLocalizations.of(context);
    final single = _targets.length == 1;
    Widget item(
      IconData icon,
      String label,
      Capability capability,
      VoidCallback action, {
      SingleActivator? shortcut,
      bool enabled = true,
    }) => MenuItemButton(
      leadingIcon: Icon(icon, size: 18),
      shortcut: shortcut,
      onPressed: enabled && _can(capability) ? action : null,
      child: Text(label),
    );
    final local = switch (_items.itemsOf(_targets)) {
      [final one] => _items.localTarget(one) != null,
      _ => false,
    };
    return [
      MenuItemButton(
        leadingIcon: const Icon(Symbols.open_in_new_rounded, size: 18),
        shortcut: const SingleActivator(LogicalKeyboardKey.enter),
        onPressed: local ? openLocal : null,
        child: Text(strings.actionOpen),
      ),
      MenuItemButton(
        leadingIcon: const Icon(Symbols.folder_open_rounded, size: 18),
        shortcut: const SingleActivator(
          LogicalKeyboardKey.enter,
          control: true,
        ),
        onPressed: local ? () => openLocal(reveal: true) : null,
        child: Text(strings.actionOpenFolder),
      ),
      MenuItemButton(
        leadingIcon: const Icon(Symbols.content_copy_rounded, size: 18),
        onPressed: _torrents.isEmpty ? null : () => unawaited(_copyMagnets()),
        child: Text(strings.copyMagnetLinks),
      ),
      const Divider(height: 8),
      item(
        Symbols.play_arrow_rounded,
        strings.actionResume,
        .startStop,
        start,
        shortcut: const SingleActivator(LogicalKeyboardKey.f3),
      ),
      item(
        Symbols.fast_forward_rounded,
        strings.actionForceStart,
        .forceStart,
        () => start(force: true),
        shortcut: const SingleActivator(LogicalKeyboardKey.f3, shift: true),
      ),
      item(
        Symbols.pause_rounded,
        strings.actionPause,
        .startStop,
        pause,
        shortcut: const SingleActivator(LogicalKeyboardKey.f4),
      ),
      const Divider(height: 8),
      SubmenuButton(
        leadingIcon: const Icon(Symbols.low_priority_rounded, size: 18),
        menuChildren: [
          for (final (priority, icon, label) in [
            (
              TorrentPriority.high,
              Symbols.keyboard_double_arrow_up_rounded,
              strings.priorityHigh,
            ),
            (
              TorrentPriority.normal,
              Symbols.drag_handle_rounded,
              strings.priorityNormal,
            ),
            (
              TorrentPriority.low,
              Symbols.keyboard_double_arrow_down_rounded,
              strings.priorityLow,
            ),
          ])
            item(icon, label, .itemSpeedLimits, () => _priority(priority)),
        ],
        child: Text(strings.priority),
      ),
      SubmenuButton(
        leadingIcon: const Icon(Symbols.format_list_numbered_rounded, size: 18),
        menuChildren: [
          for (final (move, icon, label, shortcut) in [
            (
              QueueMove.top,
              Symbols.vertical_align_top_rounded,
              strings.queueTop,
              const SingleActivator(
                LogicalKeyboardKey.digit1,
                control: true,
                shift: true,
              ),
            ),
            (
              QueueMove.up,
              Symbols.arrow_upward_rounded,
              strings.queueUp,
              const SingleActivator(LogicalKeyboardKey.digit1, control: true),
            ),
            (
              QueueMove.down,
              Symbols.arrow_downward_rounded,
              strings.queueDown,
              const SingleActivator(LogicalKeyboardKey.digit2, control: true),
            ),
            (
              QueueMove.bottom,
              Symbols.vertical_align_bottom_rounded,
              strings.queueBottom,
              const SingleActivator(
                LogicalKeyboardKey.digit2,
                control: true,
                shift: true,
              ),
            ),
          ])
            item(
              icon,
              label,
              .queueMove,
              () => queue(move),
              shortcut: shortcut,
            ),
        ],
        child: Text(strings.queue),
      ),
      item(
        Symbols.campaign_rounded,
        strings.actionReannounce,
        .reannounce,
        _reannounce,
        shortcut: const SingleActivator(LogicalKeyboardKey.keyR, control: true),
      ),
      item(Symbols.fact_check_rounded, strings.actionVerify, .verify, _verify),
      item(
        Symbols.drive_file_move_rounded,
        strings.actionMove,
        .setLocation,
        () => _single(.setLocation, DetailsActions(ref, context).move),
        shortcut: const SingleActivator(LogicalKeyboardKey.f6),
        enabled: single,
      ),
      item(
        Symbols.sell_rounded,
        strings.actionLabels,
        .labels,
        _labels,
        shortcut: const SingleActivator(LogicalKeyboardKey.f7),
      ),
      item(
        Symbols.edit_rounded,
        strings.actionRename,
        .rename,
        () => _single(.rename, DetailsActions(ref, context).rename),
        shortcut: const SingleActivator(LogicalKeyboardKey.f2),
        enabled: single,
      ),
      const Divider(height: 8),
      item(
        Symbols.playlist_remove_rounded,
        strings.actionRemoveFromList,
        .remove,
        removeFromList,
        shortcut: const SingleActivator(LogicalKeyboardKey.delete),
      ),
      item(
        Symbols.delete_forever_rounded,
        strings.actionRemoveWithData,
        .removeWithData,
        _removeWithData,
        shortcut: const SingleActivator(LogicalKeyboardKey.delete, shift: true),
      ),
      const Divider(height: 8),
      MenuItemButton(
        leadingIcon: const Icon(Symbols.tune_rounded, size: 18),
        shortcut: const SingleActivator(LogicalKeyboardKey.enter, alt: true),
        onPressed: single ? properties : null,
        child: Text(strings.properties),
      ),
    ];
  }
}

/// The filters as a list beside the table, each value with how many items
/// it has.
class FilterSidebar extends ConsumerWidget {
  /// Creates the list.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final filter = ref.watch(transferFilterProvider);
    final notifier = ref.read(transferFilterProvider.notifier);
    final sessions = ref.watch(allSessionsProvider);
    final items = [for (final (_, s) in sessions) ...s.items.values];
    int count(bool Function(DownloadItem item) test) =>
        items.where(test).length;
    final labels = {for (final item in items) ...item.labels}.toList()..sort();
    final hosts = {for (final item in items) ...hostsOf(item)}.toList()..sort();
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
      children: [
        Overline(strings.filterState),
        _Entry(
          label: strings.filterAll,
          count: items.length,
          selected: filter.states.isEmpty,
          onTap: () => {...filter.states}.forEach(notifier.toggleState),
        ),
        for (final state in StateFilter.values)
          if (!state.onlyWhenUsed ||
              count(state.matches) > 0 ||
              filter.states.contains(state))
            _Entry(
              label: stateFilterName(strings, state),
              count: count(state.matches),
              selected: filter.states.contains(state),
              onTap: () => notifier.toggleState(state),
            ),
        if (sessions.length > 1) ...[
          Overline(strings.filterServer),
          for (final (profile, session) in sessions)
            _Entry(
              leading: Monogram(profile),
              label: profile.name,
              count: session.items.length,
              selected: filter.servers.contains(profile.id),
              onTap: () => notifier.toggleServer(profile.id),
            ),
        ],
        if (labels.isNotEmpty) ...[
          Overline(strings.filterLabels),
          for (final label in labels)
            _Entry(
              leading: const Icon(Symbols.sell_rounded, size: 16),
              label: label,
              count: count((i) => i.labels.contains(label)),
              selected: filter.labels.contains(label),
              onTap: () => notifier.toggleLabel(label),
            ),
          _Entry(
            leading: const Icon(Symbols.label_off_rounded, size: 16),
            label: strings.noLabel,
            count: count((i) => i.extras is TorrentExtras && i.labels.isEmpty),
            selected: filter.labels.contains(''),
            onTap: () => notifier.toggleLabel(''),
          ),
        ],
        if (hosts.isNotEmpty) ...[
          Overline(strings.filterTrackers),
          for (final host in hosts)
            _Entry(
              leading: Icon(
                items.any(
                      (i) =>
                          hostsOf(i).contains(host) &&
                          {
                            Problem.tracker,
                            Problem.offline,
                          }.contains(problemOf(i)),
                    )
                    ? Symbols.warning_rounded
                    : Symbols.dns_rounded,
                size: 16,
              ),
              label: host,
              count: count((i) => hostsOf(i).contains(host)),
              selected: filter.hosts.contains(host),
              onTap: () => notifier.toggleHost(host),
            ),
        ],
      ],
    );
  }
}

class _Entry extends StatelessWidget {
  const new({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.leading,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme.bodySmall!.copyWith(
      fontSize: 13,
      color: selected ? colors.accentText : colors.ink,
    );
    return Material(
      color: selected ? colors.accentSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(Radii.menuItem),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.menuItem),
        child: SizedBox(
          height: Sizes.menuItem - 2,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              spacing: 8,
              children: [
                ?leading,
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: text,
                  ),
                ),
                Text('$count', style: text.copyWith(color: colors.muted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Chooses the table's columns; the name always stays.
class ColumnsButton extends ConsumerWidget {
  /// Creates the button.
  ///
  /// [compact] whether it shows its icon alone, for a narrow toolbar.
  const new({this.compact = false, super.key});

  /// Whether it shows its icon alone.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final columns = ref.watch(settingsProvider.select((s) => s.tableColumns));
    return MenuAnchor(
      menuChildren: [
        for (final column in TableColumn.values)
          if (column != .name)
            CheckboxMenuButton(
              value: columns.contains(column),
              closeOnActivate: false,
              onChanged: (shown) => ref
                  .read(settingsProvider.notifier)
                  .update(
                    (s) => s.copyWith(
                      tableColumns: shown!
                          ? _shown(s.tableColumns, column)
                          : [
                              for (final c in s.tableColumns)
                                if (c != column) c,
                            ],
                    ),
                  ),
              child: Text(columnTitle(strings, column)),
            ),
      ],
      builder: (context, controller, _) {
        void toggle() =>
            controller.isOpen ? controller.close() : controller.open();
        const icon = Icon(Symbols.view_column_rounded);
        return compact
            ? IconButton(
                tooltip: strings.columns,
                onPressed: toggle,
                icon: icon,
              )
            : OutlinedButton.icon(
                onPressed: toggle,
                icon: icon,
                label: Text(strings.columns),
              );
      },
    );
  }

  // A shown column goes after the last one that comes before it by default,
  // so the order the user dragged stays.
  static List<TableColumn> _shown(
    List<TableColumn> columns,
    TableColumn column,
  ) => [...columns]
    ..insert(columns.lastIndexWhere((c) => c.index < column.index) + 1, column);
}
