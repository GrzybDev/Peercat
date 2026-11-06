import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/state_glyph.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/local_paths.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/add/clipboard_suggestion.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/file_opener.dart';

/// Carries out commands on chosen items of any servers: one call per
/// server, and a message when a server refuses.
final class ItemActions {
  /// Creates the actions.
  ///
  /// [ref] reads the sessions.
  /// [context] shows messages and dialogs.
  const new(this.ref, this.context);

  /// Reads the sessions.
  final WidgetRef ref;

  /// Shows messages and dialogs.
  final BuildContext context;

  /// The items that still exist, in their sessions.
  ///
  /// [ids] the items.
  List<DownloadItem> itemsOf(Iterable<ItemId> ids) => [
    for (final id in ids)
      ?ref.read(sessionProvider(id.serverId)).items[id.nativeId],
  ];

  /// Whether every server of [ids] can do [capability].
  ///
  /// [ids] the items.
  /// [capability] what the servers must offer.
  bool can(Iterable<ItemId> ids, Capability capability) => ids
      .map((id) => id.serverId)
      .toSet()
      .every(
        (server) =>
            ref
                .read(sessionProvider(server))
                .info
                ?.capabilities
                .contains(capability) ??
            false,
      );

  /// Sends a command for each server's share of [ids].
  ///
  /// [ids] the items.
  /// [command] builds the command for one server's items.
  ///
  /// Returns whether every server carried it out.
  Future<bool> run(
    Iterable<ItemId> ids,
    ClientCommand Function(List<ItemId> ids) command,
  ) async {
    final strings = AppLocalizations.of(context);
    final groups = groupBy(ids, (id) => id.serverId);
    var done = true;
    for (final MapEntry(key: server, value: group) in groups.entries) {
      try {
        await ref
            .read(sessionProvider(server).notifier)
            .execute(command(group));
      } on ClientFailure catch (failure) {
        done = false;
        if (!context.mounted) return false;
        final text = switch (failure) {
          // A package that no longer waits for a start leaves the list with
          // the next poll.
          NothingToStart(gone: true) => null,
          // A start with nothing left to move is no refusal of the server.
          NothingToStart() => failureText(strings, failure),
          _ => strings.commandFailed(failureText(strings, failure)),
        };
        if (text != null) _message(text);
      }
    }
    return done;
  }

  /// Starts items; packages waiting for a start move to the downloads with
  /// the links that may download, and a message tells what moved once the
  /// start went out to a connected server. Packages already on their way
  /// are left alone.
  ///
  /// [ids] the items.
  /// [force] whether they skip the queue.
  ///
  /// Returns whether packages waiting for a start went out to their servers,
  /// rather than failing or waiting for a server that is away.
  Future<bool> start(Iterable<ItemId> ids, {bool force = false}) async {
    final strings = AppLocalizations.of(context);
    final started = ref.read(startingProvider);
    final waiting = [
      for (final item in itemsOf(ids))
        if (item.state == .collected && !started.containsKey(item.id)) item,
    ];
    final empty = {
      for (final item in waiting)
        if (hasNothingToStart(item)) item.id,
    };
    final moving = [
      for (final item in waiting)
        if (!empty.contains(item.id)) item,
    ];
    final targets = [
      for (final id in ids)
        if (!empty.contains(id) && !started.containsKey(id)) id,
    ];
    if (targets.isEmpty) {
      if (empty.isNotEmpty) _message(strings.linksAllGoneReason);
      return false;
    }
    // A start held for a server that is away shows when it is sent.
    final sent = [
      for (final item in moving)
        if (ref.read(sessionProvider(item.id.serverId)).isConnected) item,
    ];
    final starting = ref.read(startingProvider.notifier)..start(sent);
    final done = await run(targets, (group) => StartItems(group, force: force));
    if (!done) starting.end([for (final item in sent) item.id]);
    if (!done || sent.isEmpty) return false;
    if (!context.mounted) return true;
    final gone = sent
        .expand(
          (item) => switch (item.extras) {
            PackageExtras(:final links) => links,
            TorrentExtras() => const <HosterLink>[],
          },
        )
        .where((link) => link.availability == .offline)
        .length;
    _message(
      [
        strings.movedToDownloads(
          sent.length == 1
              ? strings.quotedName(sent.single.name)
              : strings.packageCount(sent.length),
        ),
        if (gone > 0) strings.goneLinksStay(gone),
        if (empty.isNotEmpty) strings.emptyPackagesStay(empty.length),
      ].join(' '),
    );
    return true;
  }

  /// Pauses items, with undo; packages waiting for a start have nothing to
  /// pause and stay out of both.
  ///
  /// [ids] the items.
  Future<void> pause(Iterable<ItemId> ids) async {
    final strings = AppLocalizations.of(context);
    final waiting = {
      for (final item in itemsOf(ids))
        if (item.state == .collected) item.id,
    };
    final targets = [
      for (final id in ids)
        if (!waiting.contains(id)) id,
    ];
    if (targets.isEmpty) return;
    final items = itemsOf(targets);
    await run(targets, StopItems.new);
    if (!context.mounted || items.isEmpty) return;
    _message(
      strings.paused(
        items.length == 1 ? items.single.name : strings.itemCount(items.length),
      ),
      undo: () => unawaited(start(targets)),
    );
  }

  /// Removes items from the list after a countdown with undo; their data
  /// stays.
  ///
  /// [ids] the items.
  void removeFromList(List<ItemId> ids) {
    final strings = AppLocalizations.of(context);
    final items = itemsOf(ids);
    final removals = ref.read(pendingRemovalsProvider.notifier)..remove(ids);
    _message(
      items.isNotEmpty && items.every((item) => item.state == .collected)
          ? strings.removedFromListOnly(ids.length)
          : strings.removedFromList(ids.length),
      undo: () => removals.undo(ids),
    );
  }

  /// Asks how to remove items, showing what each server loses; packages
  /// waiting for a start have nothing on disk, so they alone leave the list
  /// without asking.
  ///
  /// [ids] the items.
  /// [withData] whether removing the data is chosen at first.
  Future<void> remove(List<ItemId> ids, {bool withData = false}) async {
    final items = itemsOf(ids);
    if (items.isNotEmpty && items.every((item) => item.state == .collected)) {
      return removeFromList(ids);
    }
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => _RemoveDialog(items: items, withData: withData),
    );
    if (choice == null || !context.mounted) return;
    if (choice) {
      await run(ids, (group) => RemoveItems(group, deleteData: true));
    } else {
      removeFromList(ids);
    }
  }

  /// Moves items within their queues.
  ///
  /// [ids] the items.
  /// [move] where to.
  Future<void> moveInQueue(Iterable<ItemId> ids, QueueMove move) =>
      run(ids, (group) => MoveInQueue(group, move));

  /// Where an item's file or folder is on this computer, or null on a phone
  /// or when its server's paths are not mapped.
  ///
  /// [item] the item.
  String? localTarget(DownloadItem item) {
    if (ref.read(fileOpenerProvider) == null) return null;
    final server = _serverOf(item);
    return server == null
        ? null
        : localTargetOf(server, item, separator: Platform.pathSeparator);
  }

  /// Opens an item's file or folder on this computer, or shows it in the
  /// file manager; says why when it cannot.
  ///
  /// [item] the item.
  /// [reveal] whether to show it in the file manager instead.
  Future<void> openLocal(DownloadItem item, {bool reveal = false}) async {
    final strings = AppLocalizations.of(context);
    final files = ref.read(fileOpenerProvider);
    final target = localTarget(item);
    if (files == null) return;
    if (target == null) {
      final server = _serverOf(item);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(strings.openNotMapped(server?.name ?? '')),
            action: SnackBarAction(
              label: strings.openSetUp,
              onPressed: () => context.go('/settings/computer'),
            ),
          ),
        );
      return;
    }
    final opened = reveal
        ? await files.reveal(target)
        : await files.open(target);
    if (!opened && context.mounted) _message(strings.openMissing(target));
  }

  /// Copies the text to the clipboard and says so.
  ///
  /// [text] the text.
  /// [message] what was copied.
  Future<void> copy(String text, String message) async {
    await copyToClipboard(ref, text);
    if (context.mounted) _message(message);
  }

  /// Says why an action does nothing.
  ///
  /// [reason] the reason.
  void explain(String reason) => _message(reason);

  ServerProfile? _serverOf(DownloadItem item) => ref
      .read(profilesProvider)
      .firstWhereOrNull((profile) => profile.id == item.id.serverId);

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

/// The moves in a queue with their icons and names.
///
/// [strings] the texts of the user's language.
List<(QueueMove, IconData, String)> queueMoves(AppLocalizations strings) => [
  (.top, Symbols.vertical_align_top_rounded, strings.queueTop),
  (.up, Symbols.arrow_upward_rounded, strings.queueUp),
  (.down, Symbols.arrow_downward_rounded, strings.queueDown),
  (.bottom, Symbols.vertical_align_bottom_rounded, strings.queueBottom),
];

/// A sheet's row of the moves in a queue, which closes the sheet.
class QueueMoveTile extends StatelessWidget {
  /// Creates the row.
  ///
  /// [title] what moves.
  /// [onMove] called with a chosen move after the sheet closes.
  /// [tonal] whether the buttons are filled.
  const new({
    required this.title,
    required this.onMove,
    this.tonal = false,
    super.key,
  });

  /// What moves.
  final String title;

  /// Called with a chosen move after the sheet closes.
  final ValueChanged<QueueMove> onMove;

  /// Whether the buttons are filled.
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final button = tonal ? IconButton.filledTonal : IconButton.new;
    return ListTile(
      leading: const Icon(Symbols.format_list_numbered_rounded),
      title: Text(title),
      trailing: Row(
        mainAxisSize: .min,
        children: [
          for (final (move, icon, label) in queueMoves(strings))
            button(
              tooltip: label,
              onPressed: () {
                Navigator.pop(context);
                onMove(move);
              },
              icon: Icon(icon),
            ),
        ],
      ),
    );
  }
}

/// How to remove items, with each server's share and what is lost.
class _RemoveDialog extends ConsumerStatefulWidget {
  const new({required this.items, required this.withData});

  final List<DownloadItem> items;
  final bool withData;

  @override
  ConsumerState<_RemoveDialog> createState() => _RemoveDialogState();
}

class _RemoveDialogState extends ConsumerState<_RemoveDialog> {
  late bool _withData = widget.withData;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final profiles = ref.watch(profilesProvider);
    final items = widget.items;
    final byServer = groupBy(items, (item) => item.id.serverId);
    final bytes = items.fold<int>(
      0,
      (sum, item) => sum + (item.doneBytes ?? 0),
    );
    final waiting = items.where((item) => item.state == .collected).length;
    return AlertDialog(
      title: Text(strings.removeTitle(items.length)),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                for (final MapEntry(key: server, value: group)
                    in byServer.entries)
                  if (profiles.firstWhereOrNull((p) => p.id == server)
                      case final profile?)
                    Row(
                      mainAxisSize: .min,
                      spacing: 5,
                      children: [
                        Monogram(profile),
                        Text(
                          '${profile.name}: ${strings.itemCount(group.length)}',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
              ],
            ),
            ChoiceTiles<bool>(
              selected: _withData,
              onSelected: (value) => setState(() => _withData = value),
              choices: [
                Choice(
                  value: false,
                  icon: Symbols.playlist_remove_rounded,
                  title: strings.removeListOnly,
                  subtitle: strings.removeListOnlyHint,
                ),
                Choice(
                  value: true,
                  icon: Symbols.delete_forever_rounded,
                  title: strings.removeWithData,
                  subtitle: strings.removeWithDataHint,
                ),
              ],
            ),
            for (final item in items.take(6))
              Row(
                spacing: 10,
                children: [
                  StateGlyph(item.state, size: 26),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: text.bodyMedium!.copyWith(fontWeight: .w600),
                        ),
                        if (item.savePath case final path?)
                          Text(
                            path,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: PeercatTypography.mono.copyWith(
                              fontSize: 11.5,
                              color: colors.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (item.state == .collected)
                    Text(
                      strings.noFiles,
                      style: text.bodySmall!.copyWith(color: colors.muted),
                    )
                  else if (item.sizeBytes case final size?)
                    Text(
                      formats.bytesOf(item.doneBytes ?? 0, size),
                      style: text.bodySmall!.copyWith(color: colors.muted),
                    ),
                ],
              ),
            MotionSize(
              duration: Motion.toggle,
              child: _withData
                  ? Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.badSoft,
                        borderRadius: BorderRadius.circular(Radii.tile),
                      ),
                      child: Row(
                        crossAxisAlignment: .start,
                        spacing: 10,
                        children: [
                          Icon(Symbols.warning_rounded, color: colors.badText),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: .start,
                              children: [
                                Text(
                                  strings.removeDataWarning(
                                    formats.bytes(bytes),
                                  ),
                                  style: text.bodyMedium!.copyWith(
                                    color: colors.badText,
                                    fontWeight: .w700,
                                  ),
                                ),
                                Text(
                                  [
                                    strings.removeDataWarningBody,
                                    if (waiting > 0)
                                      strings.removeNoFiles(waiting),
                                  ].join(' '),
                                  style: text.bodySmall!.copyWith(
                                    color: colors.badText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton.icon(
          style: _withData
              ? FilledButton.styleFrom(
                  backgroundColor: colors.bad,
                  foregroundColor: colors.onBad,
                )
              : null,
          onPressed: () => Navigator.pop(context, _withData),
          icon: Icon(
            _withData
                ? Symbols.delete_forever_rounded
                : Symbols.playlist_remove_rounded,
          ),
          label: Text(
            _withData ? strings.removeConfirmData : strings.removeConfirmList,
          ),
        ),
      ],
    );
  }
}
