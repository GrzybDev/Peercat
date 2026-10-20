import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Carries out commands on chosen items of any servers: one call per
/// server, and a message when a server refuses.
final class ItemActions {
  /// Creates the actions.
  ///
  /// [ref] reads the sessions.
  /// [context] shows messages.
  const new(this.ref, this.context);

  /// Reads the sessions.
  final WidgetRef ref;

  /// Shows messages.
  final BuildContext context;

  /// The items that still exist, in their sessions.
  ///
  /// [ids] the items.
  List<DownloadItem> itemsOf(Iterable<ItemId> ids) => [
    for (final id in ids)
      ?ref.read(sessionProvider(id.serverId)).items[id.nativeId],
  ];

  /// Sends a command for each server's share of [ids].
  ///
  /// [ids] the items.
  /// [command] builds the command for one server's items.
  Future<void> run(
    Iterable<ItemId> ids,
    ClientCommand Function(List<ItemId> ids) command,
  ) async {
    final strings = AppLocalizations.of(context);
    final groups = groupBy(ids, (id) => id.serverId);
    for (final MapEntry(key: server, value: group) in groups.entries) {
      try {
        await ref
            .read(sessionProvider(server).notifier)
            .execute(command(group));
      } on ClientFailure catch (failure) {
        if (!context.mounted) return;
        _message(strings.commandFailed(failureText(strings, failure)));
      }
    }
  }

  /// Starts items.
  ///
  /// [ids] the items.
  /// [force] whether they skip the queue.
  Future<void> start(Iterable<ItemId> ids, {bool force = false}) =>
      run(ids, (group) => StartItems(group, force: force));

  /// Pauses items, with undo.
  ///
  /// [ids] the items.
  Future<void> pause(Iterable<ItemId> ids) async {
    final strings = AppLocalizations.of(context);
    final items = itemsOf(ids);
    await run(ids, StopItems.new);
    if (!context.mounted || items.isEmpty) return;
    _message(
      strings.paused(
        items.length == 1 ? items.single.name : strings.itemCount(items.length),
      ),
      undo: () => unawaited(start(ids)),
    );
  }

  /// Removes items from the list after a countdown with undo; their data
  /// stays.
  ///
  /// [ids] the items.
  void removeFromList(List<ItemId> ids) {
    final strings = AppLocalizations.of(context);
    final removals = ref.read(pendingRemovalsProvider.notifier)..remove(ids);
    _message(
      strings.removedFromList(ids.length),
      undo: () => removals.undo(ids),
    );
  }

  void _message(String text, {VoidCallback? undo}) {
    final strings = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: Motion.undoVisible,
          action: undo == null
              ? null
              : SnackBarAction(label: strings.undo, onPressed: undo),
        ),
      );
  }
}
