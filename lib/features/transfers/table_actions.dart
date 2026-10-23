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
