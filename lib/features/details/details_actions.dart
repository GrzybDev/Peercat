import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/dialogs.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/details/details_widgets.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_actions.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The name of a link priority.
///
/// [strings] the texts of the user's language.
/// [priority] the priority.
String priorityName(AppLocalizations strings, HosterPriority priority) =>
    switch (priority) {
      .highest => strings.priorityHighest,
      .higher => strings.priorityHigher,
      .high => strings.priorityHigh,
      .normal => strings.priorityDefault,
      .low => strings.priorityLow,
      .lower => strings.priorityLower,
      .lowest => strings.priorityLowest,
    };

/// The actions offered in an item's details and its "More" sheet.
final class DetailsActions {
  /// Creates the actions.
  ///
  /// [ref] reads the sessions.
  /// [context] shows sheets and dialogs.
  const new(this.ref, this.context);

  /// Reads the sessions.
  final WidgetRef ref;

  /// Shows sheets and dialogs.
  final BuildContext context;

  ItemActions get _items => ItemActions(ref, context);

  /// The round action that pauses an item or resumes it.
  ///
  /// [item] the item.
  Widget pauseOrResume(DownloadItem item) {
    final strings = AppLocalizations.of(context);
    final running = isRunning(item.state);
    return CircleAction(
      icon: running ? Symbols.pause_rounded : Symbols.play_arrow_rounded,
      label: running ? strings.actionPause : strings.actionResume,
      onTap: () => unawaited(
        running ? _items.pause([item.id]) : _items.start([item.id]),
      ),
    );
  }

  /// The round actions at the end of every overview's row.
  ///
  /// [item] the item.
  /// [details] its details, once fetched.
  List<Widget> closingCircles(DownloadItem item, ItemDetails? details) {
    final strings = AppLocalizations.of(context);
    return [
      CircleAction(
        icon: Symbols.drive_file_move_rounded,
        label: strings.move,
        onTap: () => unawaited(move(item)),
      ),
      CircleAction(
        icon: Symbols.more_horiz_rounded,
        label: strings.actionMore,
        onTap: () => more(item, details),
      ),
    ];
  }

  /// Copies a torrent's magnet link.
  ///
  /// [details] the torrent's details.
  void copyMagnet(TorrentDetails details) {
    final strings = AppLocalizations.of(context);
    final magnet = details.magnetLink;
    if (magnet != null) unawaited(_items.copy(magnet, strings.magnetCopied));
  }

  /// Opens every action of an item, those that remove last; a package
  /// waiting for a start offers only what its link grabber does.
  ///
  /// [item] the item.
  /// [details] its details, once fetched.
  void more(DownloadItem item, ItemDetails? details) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final torrent = item.extras is TorrentExtras;
    // Nothing is on disk and nothing downloads before a start.
    final waiting = item.state == .collected;
    final ids = [item.id];
    final can = _items.can;
    final local = waiting ? null : _items.localTarget(item);
    unawaited(
      showSheet<void>(
        context,
        (sheet) => ActionSheet(
          title: strings.actionMore,
          subtitle: item.name,
          children: [
            if (local != null) ...[
              SheetAction(
                Symbols.open_in_new_rounded,
                strings.actionOpen,
                () => unawaited(_items.openLocal(item)),
                subtitle: local,
              ),
              SheetAction(
                Symbols.folder_open_rounded,
                strings.actionOpenFolder,
                () => unawaited(_items.openLocal(item, reveal: true)),
              ),
            ],
            if (!waiting)
              SheetAction(
                Symbols.fast_forward_rounded,
                strings.actionForceStart,
                can(ids, .forceStart)
                    ? () => unawaited(_items.start(ids, force: true))
                    : null,
                subtitle: strings.actionForceStartHint,
              ),
            if (torrent) ...[
              SheetAction(
                Symbols.fact_check_rounded,
                strings.actionVerify,
                () => unawaited(_items.run(ids, VerifyItems.new)),
                subtitle: strings.actionVerifyHint,
              ),
              SheetAction(
                Symbols.campaign_rounded,
                strings.actionReannounce,
                () => unawaited(_items.run(ids, ReannounceItems.new)),
                subtitle: strings.actionReannounceHint,
              ),
            ],
            SheetAction(
              Symbols.drive_file_move_rounded,
              waiting ? strings.actionMoveFolder : strings.actionMove,
              () => unawaited(move(item)),
              subtitle: item.savePath,
            ),
            if (item.extras case PackageExtras(:final priority)
                when waiting && can(ids, .links))
              SheetAction(
                Symbols.low_priority_rounded,
                strings.priority,
                () => unawaited(packagePriority(item.id, priority)),
                subtitle: priorityName(strings, priority),
              ),
            if (waiting && can(ids, .queueMove))
              QueueMoveTile(
                title: strings.queueInLinkList,
                onMove: (move) => unawaited(_items.moveInQueue(ids, move)),
              ),
            if (torrent)
              SheetAction(
                Symbols.sell_rounded,
                strings.actionLabels,
                () => unawaited(labels([item])),
                subtitle: item.labels.isEmpty ? null : item.labels.join(', '),
              ),
            SheetAction(
              Symbols.edit_rounded,
              strings.actionRename,
              can(ids, .rename) ? () => unawaited(rename(item)) : null,
            ),
            if (details case TorrentDetails(magnetLink: _?))
              SheetAction(
                Symbols.content_copy_rounded,
                strings.actionCopyMagnet,
                () => copyMagnet(details),
              ),
            const Divider(),
            SheetAction(
              Symbols.playlist_remove_rounded,
              strings.actionRemoveFromList,
              () {
                _items.removeFromList(ids);
                Navigator.maybePop(context).ignore();
              },
              subtitle: waiting
                  ? strings.removeCollectedHint
                  : strings.actionRemoveFromListHint,
            ),
            if (!waiting)
              SheetAction(
                Symbols.delete_forever_rounded,
                strings.actionRemoveWithData,
                () => unawaited(_items.remove(ids, withData: true)),
                subtitle: strings.actionRemoveWithDataHint,
                color: colors.badText,
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  /// Asks for a priority for a package and gives it to the package with
  /// all its links, also when it had that priority already, as its links
  /// may have others.
  ///
  /// [package] the package.
  /// [current] the package's own priority.
  Future<void> packagePriority(ItemId package, HosterPriority current) async {
    final chosen = await _askPriority(current);
    if (chosen == null || !context.mounted) return;
    await _items.run([package], (ids) => SetPackagesPriority(ids, chosen));
  }

  /// Asks for a priority for a link of a package and gives it to the link.
  ///
  /// [package] the package the link belongs to.
  /// [link] the link.
  Future<void> linkPriority(ItemId package, HosterLink link) async {
    final chosen = await _askPriority(link.priority);
    if (chosen == null || chosen == link.priority || !context.mounted) return;
    await _items.run([package], (_) => SetLinksPriority([link.id], chosen));
  }

  Future<HosterPriority?> _askPriority(HosterPriority current) {
    final strings = AppLocalizations.of(context);
    return showSheet<HosterPriority>(
      context,
      (sheet) => ActionSheet(
        title: strings.priority,
        children: [
          for (final priority in HosterPriority.values.reversed)
            ListTile(
              title: Text(priorityName(strings, priority)),
              selected: priority == current,
              onTap: () => Navigator.pop(sheet, priority),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  /// Asks for a new folder and whether the data moves along.
  ///
  /// [item] the item.
  Future<void> move(DownloadItem item) async {
    final strings = AppLocalizations.of(context);
    var moveData = true;
    final folder = await askText(
      context,
      // Before a start there is no data to move, only the folder.
      title: item.state == .collected
          ? strings.targetFolder
          : strings.moveTitle,
      text: item.savePath ?? '',
      confirm: strings.move,
      decoration: InputDecoration(labelText: strings.folderOnServer),
      below: item.extras is TorrentExtras
          ? (setState) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(strings.moveData),
              subtitle: Text(strings.moveDataHint),
              value: moveData,
              onChanged: (value) => setState(() => moveData = value),
            )
          : null,
    );
    if (folder == null || folder.isEmpty || folder == item.savePath) return;
    await _items.run([
      item.id,
    ], (ids) => SetLocation(ids, folder, moveData: moveData));
  }

  /// Asks for a new name.
  ///
  /// [item] the item.
  Future<void> rename(DownloadItem item) async {
    final name = await askText(
      context,
      title: AppLocalizations.of(context).actionRename,
      text: item.name,
    );
    if (name == null || name.isEmpty || name == item.name) return;
    await _items.run([item.id], (_) => RenameItem(item.id, name));
  }

  /// Asks for a tracker to add to a torrent.
  ///
  /// [item] the torrent.
  Future<void> addTracker(DownloadItem item) async {
    final strings = AppLocalizations.of(context);
    final url = await askText(
      context,
      title: strings.addTrackerTitle,
      confirm: strings.addTracker,
      keyboardType: .url,
      decoration: InputDecoration(
        labelText: strings.trackerUrl,
        hintText: 'udp://tracker.example.org:6969/announce',
      ),
    );
    if (url == null || Uri.tryParse(url)?.hasScheme != true) return;
    await _items.run([item.id], (_) => AddTrackers(item.id, [url]));
  }

  /// Edits the labels of torrents: chips with crosses, suggestions from
  /// every server, and for several torrents whether to add, remove or
  /// replace.
  ///
  /// [items] the torrents.
  Future<void> labels(List<DownloadItem> items) async {
    if (!_items.can([for (final i in items) i.id], Capability.labels)) return;
    final result = await showSheet<_LabelEdit>(
      context,
      (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: _LabelsEditor(items: items),
      ),
    );
    if (result == null) return;
    for (final item in items) {
      final next = switch (result.mode) {
        _LabelMode.add => {...item.labels, ...result.added},
        _LabelMode.remove => item.labels.difference({
          ...result.added,
          ...result.removed,
        }),
        _LabelMode.replace => result.added,
      }.difference(result.removed);
      if (next.length == item.labels.length && next.containsAll(item.labels)) {
        continue;
      }
      await _items.run([item.id], (ids) => SetLabels(ids, next));
    }
  }
}

enum _LabelMode { add, remove, replace }

final class _LabelEdit {
  const new(this.mode, this.added, this.removed);

  final _LabelMode mode;
  final Set<String> added;
  final Set<String> removed;
}

class _LabelsEditor extends ConsumerStatefulWidget {
  const new({required this.items});

  final List<DownloadItem> items;

  @override
  ConsumerState<_LabelsEditor> createState() => _LabelsEditorState();
}

class _LabelsEditorState extends ConsumerState<_LabelsEditor> {
  final _controller = TextEditingController();
  late final Map<String, int> _current =
      {
        for (final item in widget.items)
          for (final label in item.labels) label: 0,
      }..updateAll(
        (label, _) =>
            widget.items.where((i) => i.labels.contains(label)).length,
      );
  final _added = <String>{};
  final _removed = <String>{};
  _LabelMode _mode = .add;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add(String label) {
    final value = label.trim();
    if (value.isEmpty) return;
    setState(() {
      _added.add(value);
      _removed.remove(value);
      _controller.clear();
    });
  }

  // A label on only some of the torrents shows on how many.
  String _chipLabel(String label, AppLocalizations strings) {
    final count = widget.items.length;
    final on = _current[label];
    if (count == 1 || on == null || on == count || _added.contains(label)) {
      return label;
    }
    return '$label  ${strings.activeOf(on, count)}';
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final many = widget.items.length > 1;
    final known = <String, int>{};
    for (final (_, session) in ref.watch(allSessionsProvider)) {
      for (final item in session.items.values) {
        for (final label in item.labels) {
          known[label] = (known[label] ?? 0) + 1;
        }
      }
    }
    final query = _controller.text.trim().toLowerCase();
    final suggestions = known.keys
        .where(
          (label) =>
              label.toLowerCase().contains(query) &&
              !_added.contains(label) &&
              !_current.containsKey(label),
        )
        .take(5)
        .toList();
    final shown = {
      for (final label in _current.keys)
        if (!_removed.contains(label)) label,
      ..._added,
    };
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 10,
          children: [
            Text(
              many
                  ? '${strings.filterLabels} · '
                        '${strings.torrentCount(widget.items.length)}'
                  : strings.filterLabels,
              style: text.headlineSmall,
            ),
            if (many)
              ChoiceTiles<_LabelMode>(
                selected: _mode,
                onSelected: (mode) => setState(() => _mode = mode),
                choices: [
                  Choice(
                    value: .add,
                    icon: Symbols.add_rounded,
                    title: strings.labelsAdd,
                    subtitle: strings.labelsAddHint,
                  ),
                  Choice(
                    value: .remove,
                    icon: Symbols.remove_rounded,
                    title: strings.labelsRemove,
                    subtitle: strings.labelsRemoveHint,
                  ),
                  Choice(
                    value: .replace,
                    icon: Symbols.swap_horiz_rounded,
                    title: strings.labelsReplace,
                    subtitle: strings.labelsReplaceHint,
                  ),
                ],
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final label in shown)
                  InputChip(
                    selected: true,
                    showCheckmark: false,
                    avatar: const Icon(Symbols.sell_rounded),
                    label: Text(_chipLabel(label, strings)),
                    onDeleted: () => setState(() {
                      _added.remove(label);
                      if (_current.containsKey(label)) _removed.add(label);
                    }),
                  ),
              ],
            ),
            TextField(
              controller: _controller,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              onSubmitted: _add,
              decoration: InputDecoration(
                prefixIcon: const Icon(Symbols.sell_rounded),
                hintText: strings.labelHint,
              ),
            ),
            if (query.isNotEmpty || suggestions.isNotEmpty)
              Material(
                color: colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Radii.tile),
                  side: BorderSide(color: colors.line),
                ),
                child: Column(
                  children: [
                    for (final label in suggestions)
                      ListTile(
                        leading: const Icon(Symbols.sell_rounded),
                        title: Text(label),
                        subtitle: Text(strings.torrentCount(known[label]!)),
                        trailing: FilledButton.tonal(
                          onPressed: () => _add(label),
                          child: Text(strings.add),
                        ),
                      ),
                    if (query.isNotEmpty &&
                        !known.containsKey(_controller.text.trim()))
                      ListTile(
                        leading: const Icon(Symbols.add_circle_rounded),
                        title: Text(
                          strings.createLabel(_controller.text.trim()),
                        ),
                        subtitle: Text(strings.createLabelHint),
                        onTap: () => _add(_controller.text),
                      ),
                  ],
                ),
              ),
            Row(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(strings.cancel),
                ),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(
                      context,
                      _LabelEdit(
                        many ? _mode : .replace,
                        many ? _added : shown,
                        _removed,
                      ),
                    ),
                    child: Text(
                      many
                          ? strings.saveFor(widget.items.length)
                          : strings.save,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
