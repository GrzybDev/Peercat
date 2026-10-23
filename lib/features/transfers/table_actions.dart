import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/details/details_actions.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_actions.dart';
import 'package:peercat/features/transfers/transfer_list.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The items the table acts on: the selection, or the focused item alone.
final tableTargetsProvider = Provider<List<ItemId>>((ref) {
  final selection = ref.watch(selectionProvider);
  final focused = ref.watch(focusedItemProvider);
  return selection.isNotEmpty ? [...selection] : [?focused];
});

/// The states of the items the table acts on, which decide what its
/// buttons offer.
final tableTargetStatesProvider = Provider<List<ItemState?>>(
  (ref) => [
    for (final id in ref.watch(tableTargetsProvider))
      ref.watch(
        sessionProvider(id.serverId).select((s) => s.items[id.nativeId]?.state),
      ),
  ],
);

/// The commands of the table's selection, as menu entries with their keys
/// and as shortcuts, offered only where every chosen server can do them and
/// where the chosen items' states let them do something.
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

  List<DownloadItem> get _chosen => _items.itemsOf(_targets);

  int get _waiting => _chosen.where((item) => item.state == .collected).length;

  // Packages waiting for a start have nothing on disk yet.
  bool get _onlyWaiting {
    final chosen = _chosen;
    return chosen.isNotEmpty &&
        chosen.every((item) => item.state == .collected);
  }

  bool get _startable =>
      _chosen.any((item) => !isRunning(item.state) && !hasNothingToStart(item));

  bool get _pausable => _chosen.any((item) => isRunning(item.state));

  /// The name of the start: "Start" when every chosen item waits for one.
  String get startLabel {
    final strings = AppLocalizations.of(context);
    return _onlyWaiting ? strings.start : strings.actionResume;
  }

  /// Why the chosen items cannot be paused, or null when they can.
  String? get pauseReason {
    final strings = AppLocalizations.of(context);
    if (_targets.isEmpty || _pausable) return null;
    return _onlyWaiting ? strings.pauseWaitingReason : strings.allStoppedReason;
  }

  /// Starts the chosen items; when they are packages whose files are all
  /// gone, says so instead.
  ///
  /// [force] whether they skip the queue.
  void start({bool force = false}) {
    if (!_can(force ? .forceStart : .startStop)) return;
    if (force ? _waiting == 0 : _startable) {
      unawaited(_items.start(_targets, force: force));
    } else if (!force && _chosen.any(hasNothingToStart)) {
      _items.explain(AppLocalizations.of(context).linksAllGoneReason);
    }
  }

  /// Pauses the chosen items.
  void pause() {
    if (_can(.startStop) && _pausable) unawaited(_items.pause(_targets));
  }

  /// Opens the file or folder of the one chosen item on this computer, or
  /// shows it in the file manager.
  ///
  /// [reveal] whether to show it in the file manager.
  void openLocal({bool reveal = false}) {
    if (_chosen case [final item] when item.state != .collected) {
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
    if (_can(.removeWithData) && !_onlyWaiting) {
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

  void _packagePriority(HosterPriority priority) {
    if (_can(.links)) {
      unawaited(
        _items.run(_targets, (ids) => SetPackagesPriority(ids, priority)),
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
    // What the chosen items' states rule out is greyed with the reason,
    // which hovering shows.
    Widget item(
      IconData icon,
      String label,
      Capability capability,
      VoidCallback action, {
      SingleActivator? shortcut,
      bool enabled = true,
      String? reason,
    }) {
      final button = MenuItemButton(
        leadingIcon: Icon(icon, size: 18),
        shortcut: shortcut,
        onPressed: enabled && _can(capability) ? action : null,
        child: Text(label),
      );
      return enabled || reason == null
          ? button
          : Tooltip(message: reason, child: button);
    }

    final noFiles = _onlyWaiting ? strings.noFilesReason : null;
    final local = switch (_chosen) {
      [final one] => one.state != .collected && _items.localTarget(one) != null,
      _ => false,
    };
    Widget open(
      String label,
      IconData icon,
      SingleActivator key, {
      required bool reveal,
    }) {
      final button = MenuItemButton(
        leadingIcon: Icon(icon, size: 18),
        shortcut: key,
        onPressed: local ? () => openLocal(reveal: reveal) : null,
        child: Text(label),
      );
      return noFiles == null
          ? button
          : Tooltip(message: noFiles, child: button);
    }

    final waiting = _waiting;
    return [
      open(
        strings.actionOpen,
        Symbols.open_in_new_rounded,
        const SingleActivator(LogicalKeyboardKey.enter),
        reveal: false,
      ),
      open(
        strings.actionOpenFolder,
        Symbols.folder_open_rounded,
        const SingleActivator(LogicalKeyboardKey.enter, control: true),
        reveal: true,
      ),
      MenuItemButton(
        leadingIcon: const Icon(Symbols.content_copy_rounded, size: 18),
        onPressed: _torrents.isEmpty ? null : () => unawaited(_copyMagnets()),
        child: Text(strings.copyMagnetLinks),
      ),
      const Divider(height: 8),
      item(
        Symbols.play_arrow_rounded,
        startLabel,
        .startStop,
        start,
        shortcut: const SingleActivator(LogicalKeyboardKey.f3),
        enabled: _startable,
        reason: _chosen.every((item) => isRunning(item.state))
            ? strings.allRunningReason
            : strings.linksAllGoneReason,
      ),
      item(
        Symbols.fast_forward_rounded,
        strings.actionForceStart,
        .forceStart,
        () => start(force: true),
        shortcut: const SingleActivator(LogicalKeyboardKey.f3, shift: true),
        enabled: waiting == 0,
        reason: strings.forceStartWaitingReason(waiting),
      ),
      item(
        Symbols.pause_rounded,
        strings.actionPause,
        .startStop,
        pause,
        shortcut: const SingleActivator(LogicalKeyboardKey.f4),
        enabled: _pausable,
        reason: pauseReason,
      ),
      const Divider(height: 8),
      SubmenuButton(
        leadingIcon: const Icon(Symbols.low_priority_rounded, size: 18),
        menuChildren: _onlyWaiting
            ? [
                for (final (priority, icon) in [
                  (
                    HosterPriority.highest,
                    Symbols.keyboard_double_arrow_up_rounded,
                  ),
                  (
                    HosterPriority.higher,
                    Symbols.keyboard_double_arrow_up_rounded,
                  ),
                  (HosterPriority.high, Symbols.keyboard_arrow_up_rounded),
                  (HosterPriority.normal, Symbols.drag_handle_rounded),
                  (HosterPriority.low, Symbols.keyboard_arrow_down_rounded),
                  (
                    HosterPriority.lower,
                    Symbols.keyboard_double_arrow_down_rounded,
                  ),
                  (
                    HosterPriority.lowest,
                    Symbols.keyboard_double_arrow_down_rounded,
                  ),
                ])
                  item(
                    icon,
                    priorityName(strings, priority),
                    .links,
                    () => _packagePriority(priority),
                  ),
              ]
            : [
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
                  item(
                    icon,
                    label,
                    .itemSpeedLimits,
                    () => _priority(priority),
                  ),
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
        _onlyWaiting ? strings.actionMoveFolder : strings.actionMove,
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
        enabled: noFiles == null,
        reason: noFiles,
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
