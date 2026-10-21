import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/live_values.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/number_stepper.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/details/details_actions.dart';
import 'package:peercat/features/details/details_widgets.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_actions.dart';
import 'package:peercat/features/transfers/item_presentation.dart';
import 'package:peercat/l10n/app_localizations.dart';

// Below this width the three sections of a dense overview leave their facts
// too narrow to read, so they stack.
const _sideBySide = 760.0;

/// The numbers, actions and facts of a torrent.
class TorrentOverview extends ConsumerWidget {
  /// Creates the tab.
  ///
  /// [item] the torrent.
  /// [details] its details, once fetched.
  /// [dense] whether the facts stand side by side where there is room, under
  /// a thin bar, as in the panel under the desktop table.
  const new({
    required this.item,
    required this.details,
    this.dense = false,
    super.key,
  });

  /// The torrent.
  final DownloadItem item;

  /// Its details, once fetched.
  final ItemDetails? details;

  /// Whether the facts stand side by side where there is room, under a thin
  /// bar.
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final extras = item.extras as TorrentExtras;
    final details = this.details is TorrentDetails
        ? this.details! as TorrentDetails
        : null;
    final now = ref.read(clockProvider)();
    final actions = DetailsActions(ref, context);
    final running = isRunning(item.state);
    final size = item.sizeBytes ?? 0;
    final done = item.doneBytes ?? 0;
    final look = ItemPresentation.of(
      item,
      strings: strings,
      formats: formats,
      colors: colors,
      now: now,
      relativeDates: ref.watch(settingsProvider.select((s) => s.relativeDates)),
    );
    final options = details?.options;
    final sections = [
      (
        strings.sectionTransfer,
        [
          Fact(label: strings.factState, value: look.label),
          Fact(
            label: strings.factLeft,
            value: item.eta == null ? '—' : formats.duration(item.eta!),
            note: size == 0 ? null : formats.bytes(size - done),
          ),
          Fact(
            label: strings.factSize,
            value: size == 0 ? '—' : formats.bytes(size),
            note: extras.totalBytes == null || extras.totalBytes == size
                ? null
                : strings.ofTotal(formats.bytes(extras.totalBytes!)),
          ),
          Fact(
            label: strings.factDone,
            value: formats.percent(item.progress ?? 0),
            note: formats.bytes(done),
          ),
          Fact(
            label: strings.factDownloaded,
            value: formats.bytes(extras.downloadedEverBytes),
          ),
          Fact(
            label: strings.factUploaded,
            value: formats.bytes(extras.uploadedEverBytes),
          ),
          Fact(
            label: strings.factRatio,
            value: extras.ratio == null ? '—' : formats.ratio(extras.ratio!),
            note: strings.seedingFor(formats.duration(extras.seedingTime)),
          ),
          if (details != null) ...[
            Fact(
              label: strings.factWasted,
              value: formats.bytes(details.corruptBytes),
            ),
            Fact(
              label: strings.factDownloadingTime,
              value: formats.duration(details.downloadingTime),
            ),
            Fact(
              label: strings.factDownloadLimit,
              value: options!.downloadLimited
                  ? formats.speed(options.downloadLimit)
                  : strings.noLimit,
            ),
            Fact(
              label: strings.factUploadLimit,
              value: options.uploadLimited
                  ? formats.speed(options.uploadLimit)
                  : strings.noLimit,
            ),
          ],
        ],
      ),
      (
        strings.sectionSwarm,
        [
          Fact(
            label: strings.factSeeders,
            value: '${extras.peersSendingToUs}',
            note: details?.swarmSeeders == null
                ? null
                : strings.ofTotal(formats.count(details!.swarmSeeders!)),
          ),
          Fact(
            label: strings.factPeersGetting,
            value: '${extras.peersGettingFromUs}',
            note: details?.swarmLeechers == null
                ? null
                : strings.ofTotal(formats.count(details!.swarmLeechers!)),
          ),
          if (details != null) ...[
            Fact(
              label: strings.factPeerLimit,
              value: '${details.options.peerLimit}',
            ),
            Fact(
              label: strings.factAvailability,
              value: size == 0
                  ? '—'
                  : formats.percent(
                      ((done + details.availableBytes) / size).clamp(0, 1),
                    ),
            ),
          ],
          if (extras.trackerHost case final host?)
            Fact(label: strings.factTracker, value: host),
          if (_nextAnnounce(details, now) case final next?)
            Fact(
              label: strings.factNextAnnounce,
              value: formats.duration(next.difference(now)),
              note: formats.time(next),
            ),
          Fact(
            label: strings.factLastActive,
            value: extras.lastActiveAt == null
                ? '—'
                : formats.moment(
                    extras.lastActiveAt!,
                    now,
                    relative: ref.watch(
                      settingsProvider.select((s) => s.relativeDates),
                    ),
                  ),
          ),
        ],
      ),
      (
        strings.sectionTorrent,
        [
          Fact(
            label: strings.factHash,
            value: extras.infoHash,
            mono: true,
            wide: true,
          ),
          if (details?.magnetLink case final magnet?)
            Fact(
              label: strings.factMagnet,
              value: magnet,
              mono: true,
              wide: true,
              action: strings.copy,
              onAction: () => actions.copyMagnet(details!),
            ),
          if (details?.comment case final comment?)
            Fact(label: strings.factComment, value: comment, wide: true),
          if (details?.createdAt case final created?)
            Fact(
              label: strings.factCreated,
              value: formats.date(created),
              note: details?.creator,
            ),
          Fact(
            label: strings.factPrivate,
            value: extras.isPrivate ? strings.yes : strings.no,
          ),
          Fact(
            label: strings.factLocation,
            value: item.savePath ?? '—',
            mono: true,
            wide: true,
            action: strings.move,
            onAction: () => unawaited(actions.move(item)),
          ),
          if (item.addedAt case final added?)
            Fact(label: strings.factAdded, value: formats.date(added)),
          Fact(
            label: strings.factFinished,
            value: item.finishedAt == null
                ? '—'
                : formats.date(item.finishedAt!),
          ),
          Fact(
            label: strings.factQueuePosition,
            value: '${extras.queuePosition + 1}',
          ),
          Fact(
            label: strings.factLabels,
            value: item.labels.join(', '),
            wide: true,
            action: strings.edit,
            onAction: () => unawaited(actions.labels([item])),
            child: item.labels.isEmpty
                ? Text('—', style: text.bodyLarge)
                : Wrap(
                    spacing: 6,
                    children: [
                      for (final label in item.labels)
                        Chip(
                          avatar: const Icon(Symbols.sell_rounded),
                          label: Text(label),
                          visualDensity: .compact,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    ];
    final stacked = [
      for (final (title, facts) in sections) ...[
        Overline(title),
        FactGrid(facts),
      ],
    ];
    return ListView(
      padding: detailsTabPadding,
      children: [
        if (dense)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              spacing: 12,
              children: [
                Expanded(
                  child: ProgressLine(
                    value: item.progress ?? 0,
                    color: look.styleOf(colors).bar,
                    track: colors.sunk,
                    striped: item.state == .verifying,
                    height: 8,
                  ),
                ),
                Text(
                  [
                    formats.percent(item.progress ?? 0),
                    if (size > 0) formats.bytesOf(done, size),
                    if (item.eta case final eta?) formats.duration(eta),
                  ].join(' · '),
                  style: text.bodySmall!.copyWith(color: colors.ink2),
                ),
              ],
            ),
          )
        else ...[
          ProgressHero(
            fraction: item.progress ?? 0,
            percentText: formats.percent,
            detail: size == 0 ? '' : formats.bytesOf(done, size),
            trailingLabel: item.eta == null ? null : strings.factLeft,
            trailing: item.eta == null
                ? null
                : Text(formats.duration(item.eta!), style: text.titleMedium),
          ),
          const SizedBox(height: 10),
          ProgressLine(
            value: item.progress ?? 0,
            color: look.styleOf(colors).bar,
            track: colors.sunk,
            striped: item.state == .verifying,
            height: 10,
          ),
          if (details != null && details.availableBytes >= 0 && size > 0) ...[
            const SizedBox(height: 4),
            ProgressLine(
              value: ((done + details.availableBytes) / size).clamp(0, 1),
              color: colors.good,
            ),
          ],
          const SizedBox(height: 14),
          GroupCard(
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: .stretch,
                  children: [
                    for (final (index, (label, value, color)) in [
                      (
                        strings.factDownloadSpeed,
                        item.downloadRate,
                        colors.down,
                      ),
                      (strings.factUploadSpeed, item.uploadRate, colors.up),
                    ].indexed) ...[
                      if (index > 0)
                        VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: colors.line,
                        ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: .start,
                            spacing: 2,
                            children: [
                              Text(
                                label,
                                style: text.bodySmall!.copyWith(
                                  color: colors.muted,
                                ),
                              ),
                              LiveNumber(
                                value: value.toDouble(),
                                format: (v) => formats.speed(v.round()),
                                style: text.titleMedium!.copyWith(color: color),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    VerticalDivider(width: 1, thickness: 1, color: colors.line),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: .start,
                          spacing: 2,
                          children: [
                            Text(
                              strings.factSeeders,
                              style: text.bodySmall!.copyWith(
                                color: colors.muted,
                              ),
                            ),
                            Text.rich(
                              TextSpan(
                                text: '${extras.peersSendingToUs}',
                                children: [
                                  if (details?.swarmSeeders case final swarm?)
                                    TextSpan(
                                      text: ' ${strings.ofTotal('$swarm')}',
                                      style: text.bodySmall!.copyWith(
                                        color: colors.muted,
                                      ),
                                    ),
                                ],
                              ),
                              style: text.titleMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: .spaceAround,
            children: [
              CircleAction(
                icon: running
                    ? Symbols.pause_rounded
                    : Symbols.play_arrow_rounded,
                label: running ? strings.actionPause : strings.actionResume,
                onTap: () => unawaited(
                  running
                      ? ItemActions(ref, context).pause([item.id])
                      : ItemActions(ref, context).start([item.id]),
                ),
              ),
              CircleAction(
                icon: Symbols.campaign_rounded,
                label: strings.announce,
                onTap: () => unawaited(
                  ItemActions(ref, context).run([item.id], ReannounceItems.new),
                ),
              ),
              CircleAction(
                icon: Symbols.fact_check_rounded,
                label: strings.verify,
                onTap: () => unawaited(
                  ItemActions(ref, context).run([item.id], VerifyItems.new),
                ),
              ),
              CircleAction(
                icon: Symbols.drive_file_move_rounded,
                label: strings.move,
                onTap: () => unawaited(actions.move(item)),
              ),
              CircleAction(
                icon: Symbols.more_horiz_rounded,
                label: strings.actionMore,
                onTap: () => actions.more(item, details),
              ),
            ],
          ),
        ],
        if (dense)
          LayoutBuilder(
            builder: (context, constraints) =>
                constraints.maxWidth >= _sideBySide
                ? Row(
                    crossAxisAlignment: .start,
                    spacing: 16,
                    children: [
                      for (final (title, facts) in sections)
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .stretch,
                            children: [Overline(title), FactGrid(facts)],
                          ),
                        ),
                    ],
                  )
                : Column(crossAxisAlignment: .stretch, children: stacked),
          )
        else
          ...stacked,
        Overline(strings.sectionMessages),
        if (item.errorText case final error?)
          _Message(
            title: switch (extras.problem) {
              .trackerWarning => strings.trackerWarning,
              .trackerError => strings.trackerErrorTitle,
              .localError || .none => strings.stateError,
            },
            body: error,
            error: extras.problem == .localError,
          ),
        const SizedBox(height: 8),
        RawStateBox(item.rawState, problem: extras.problem.index),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const new({required this.title, required this.body, required this.error});

  final String title;
  final String body;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final (background, foreground) = error
        ? (colors.badSoft, colors.badText)
        : (colors.attnSoft, colors.attnText);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(Radii.tile),
      ),
      child: Row(
        crossAxisAlignment: .start,
        spacing: 12,
        children: [
          Icon(Symbols.warning_rounded, color: foreground),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              spacing: 2,
              children: [
                Text(
                  title,
                  style: text.titleSmall!.copyWith(color: foreground),
                ),
                Text(body, style: text.bodySmall!.copyWith(color: foreground)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The server's own description of an item's state, for its overview.
class RawStateBox extends StatelessWidget {
  /// Creates the box.
  ///
  /// [raw] the server's own description of the state.
  /// [problem] the server's error code, shown when it is not zero.
  const new(this.raw, {this.problem, super.key});

  /// The server's own description of the state.
  final String raw;

  /// The server's error code, shown when it is not zero.
  final int? problem;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(Radii.tile),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        crossAxisAlignment: .start,
        spacing: 4,
        children: [
          Text(
            strings.rawState,
            style: Theme.of(context).textTheme.bodySmall!
                .copyWith(color: colors.muted),
          ),
          SelectableText(
            [
              raw,
              if (problem case final problem? when problem > 0)
                'error $problem',
            ].join(' · '),
            style: PeercatTypography.mono.copyWith(
              color: colors.ink,
              fontSize: 13.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// A node of the files tree.
final class _Node {
  new(this.name, this.path, this.depth);

  final String name;
  final String path;
  final int depth;
  final children = <_Node>[];
  TorrentFileEntry? file;

  Iterable<TorrentFileEntry> get files sync* {
    if (file case final file?) yield file;
    for (final child in children) {
      yield* child.files;
    }
  }
}

/// The files of a torrent as a tree with a three-state choice per folder,
/// built lazily: only the rows on screen are laid out.
class TorrentFiles extends ConsumerStatefulWidget {
  /// Creates the tab.
  ///
  /// [item] the torrent.
  /// [details] its details, once fetched.
  const new({required this.item, required this.details, super.key});

  /// The torrent.
  final DownloadItem item;

  /// Its details, once fetched.
  final ItemDetails? details;

  @override
  ConsumerState<TorrentFiles> createState() => _TorrentFilesState();
}

class _TorrentFilesState extends ConsumerState<TorrentFiles> {
  final _collapsed = <String>{};
  final _chosen = <int>{};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final details = widget.details;
    if (details is! TorrentDetails) return const DetailsLoading();
    final files = details.files;
    final root = _Node('', '', -1);
    for (final file in files) {
      if (_query.isNotEmpty &&
          !file.path.toLowerCase().contains(_query.toLowerCase())) {
        continue;
      }
      var node = root;
      final parts = file.path.split('/');
      for (final (index, part) in parts.indexed) {
        final path = parts.take(index + 1).join('/');
        var child = node.children.firstWhereOrNull((n) => n.name == part);
        if (child == null) {
          child = _Node(part, path, index);
          node.children.add(child);
        }
        node = child;
      }
      node.file = file;
    }
    final rows = <_Node>[];
    void visit(_Node node) {
      for (final child in node.children) {
        rows.add(child);
        if (!_collapsed.contains(child.path)) visit(child);
      }
    }

    visit(root);
    final wanted = files.where((file) => file.wanted);
    final wantedBytes = wanted.fold<int>(
      0,
      (sum, file) => sum + file.sizeBytes,
    );
    final totalBytes = files.fold<int>(0, (sum, file) => sum + file.sizeBytes);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            onChanged: (value) => setState(() => _query = value),
            decoration: InputDecoration(
              hintText: strings.searchFiles,
              prefixIcon: const Icon(Symbols.search_rounded),
              filled: true,
              fillColor: colors.sunk,
              border: const OutlineInputBorder(borderSide: BorderSide.none),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
          child: Text(
            strings.filesChosen(
              formats.bytesOf(wantedBytes, totalBytes),
              wanted.length,
              files.length,
            ),
            style: text.bodySmall!.copyWith(fontWeight: .w700),
          ),
        ),
        Divider(height: 1, color: colors.line),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemExtent: 56,
            itemBuilder: (context, index) => _FileRow(
              node: rows[index],
              collapsed: _collapsed.contains(rows[index].path),
              chosen:
                  rows[index].file != null &&
                  _chosen.contains(rows[index].file!.index),
              onToggleCollapse: () => setState(() {
                if (!_collapsed.remove(rows[index].path)) {
                  _collapsed.add(rows[index].path);
                }
              }),
              onWanted: (wanted) => _setWanted(rows[index], wanted),
              onChoose: () => setState(() {
                final file = rows[index].file;
                if (file != null && !_chosen.remove(file.index)) {
                  _chosen.add(file.index);
                }
              }),
            ),
          ),
        ),
        MotionSize(
          duration: Motion.toggle,
          child: _chosen.isEmpty
              ? const SizedBox(width: double.infinity)
              : _PriorityBar(
                  count: _chosen.length,
                  current: files
                      .where((f) => _chosen.contains(f.index))
                      .map((f) => f.wanted ? f.priority : null)
                      .toSet(),
                  onSelected: _setPriority,
                ),
        ),
      ],
    );
  }

  void _setWanted(_Node node, bool wanted) {
    final files = [for (final file in node.files) file.index];
    if (files.isEmpty) return;
    unawaited(
      ItemActions(ref, context).run([
        widget.item.id,
      ], (_) => SetFilesWanted(widget.item.id, files, wanted: wanted)),
    );
  }

  void _setPriority(TorrentPriority? priority) {
    final files = [..._chosen];
    final actions = ItemActions(ref, context);
    final id = widget.item.id;
    unawaited(
      priority == null
          ? actions.run([id], (_) => SetFilesWanted(id, files, wanted: false))
          : actions
                .run([id], (_) => SetFilesWanted(id, files, wanted: true))
                .then(
                  (_) => actions.run([
                    id,
                  ], (_) => SetFilesPriority(id, files, priority)),
                ),
    );
    setState(_chosen.clear);
  }
}

class _FileRow extends StatelessWidget {
  const new({
    required this.node,
    required this.collapsed,
    required this.chosen,
    required this.onToggleCollapse,
    required this.onWanted,
    required this.onChoose,
  });

  final _Node node;
  final bool collapsed;
  final bool chosen;
  final VoidCallback onToggleCollapse;
  final ValueChanged<bool> onWanted;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final files = node.files.toList();
    final size = files.fold<int>(0, (sum, f) => sum + f.sizeBytes);
    final done = files.fold<int>(0, (sum, f) => sum + f.doneBytes);
    final wanted = files.where((f) => f.wanted).length;
    final value = wanted == files.length
        ? true
        : wanted == 0
        ? false
        : null;
    final file = node.file;
    return InkWell(
      onTap: file == null ? onToggleCollapse : onChoose,
      onLongPress: file == null ? null : onChoose,
      child: AnimatedContainer(
        duration: motion(context, Motion.toggle),
        color: chosen ? colors.accentSoft : colors.surface.withValues(alpha: 0),
        padding: EdgeInsetsDirectional.only(
          start: 8 + node.depth * 18.0,
          end: 12,
        ),
        child: Row(
          spacing: 6,
          children: [
            SizedBox(
              width: 28,
              child: file == null
                  ? Icon(
                      collapsed
                          ? Symbols.chevron_right_rounded
                          : Symbols.expand_more_rounded,
                      size: 20,
                    )
                  : null,
            ),
            Checkbox(
              value: value,
              tristate: true,
              onChanged: (_) => onWanted(value != true),
            ),
            Icon(
              file == null ? Symbols.folder_rounded : fileIconOf(node.name),
              size: 20,
              color: colors.ink2,
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: .center,
                crossAxisAlignment: .start,
                children: [
                  Text(
                    node.name,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: text.bodyMedium!.copyWith(
                      fontWeight: .w600,
                      color: value == false ? colors.muted : colors.ink,
                    ),
                  ),
                  Text(
                    file == null
                        ? '${strings.fileCount(files.length)} · '
                              '${formats.bytes(size)}'
                        : '${formats.bytes(size)} · '
                              '${formats.percent(size == 0 ? 1 : done / size)}',
                    style: text.bodySmall!.copyWith(color: colors.muted),
                  ),
                ],
              ),
            ),
            if (file != null) _PriorityPill(file: file),
          ],
        ),
      ),
    );
  }
}

class _PriorityPill extends StatelessWidget {
  const new({required this.file});

  final TorrentFileEntry file;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final (icon, label, color) = !file.wanted
        ? (Symbols.block_rounded, strings.prioritySkip, colors.muted)
        : switch (file.priority) {
            .high => (
              Symbols.arrow_upward_rounded,
              strings.priorityHigh,
              colors.accentText,
            ),
            .normal => (
              Symbols.remove_rounded,
              strings.priorityNormal,
              colors.ink2,
            ),
            .low => (
              Symbols.arrow_downward_rounded,
              strings.priorityLow,
              colors.ink2,
            ),
          };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: file.wanted && file.priority == .high
            ? colors.accentSoft
            : colors.sunk,
        borderRadius: BorderRadius.circular(Radii.tag),
      ),
      child: Row(
        mainAxisSize: .min,
        spacing: 3,
        children: [
          Icon(icon, size: 14, color: color),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall!
                .copyWith(color: color, fontWeight: .w700),
          ),
        ],
      ),
    );
  }
}

class _PriorityBar extends StatelessWidget {
  const new({
    required this.count,
    required this.current,
    required this.onSelected,
  });

  final int count;
  final Set<TorrentPriority?> current;
  final ValueChanged<TorrentPriority?> onSelected;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    return Material(
      color: colors.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            crossAxisAlignment: .start,
            spacing: 8,
            children: [
              Text(
                strings.filesSelectedCount(count),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              ChoiceTiles<TorrentPriority?>(
                selected: current.length == 1 ? current.single : null,
                onSelected: onSelected,
                choices: [
                  Choice(
                    value: null,
                    icon: Symbols.block_rounded,
                    title: strings.prioritySkip,
                  ),
                  Choice(
                    value: .low,
                    icon: Symbols.arrow_downward_rounded,
                    title: strings.priorityLow,
                  ),
                  Choice(
                    value: .normal,
                    icon: Symbols.remove_rounded,
                    title: strings.priorityNormal,
                  ),
                  Choice(
                    value: .high,
                    icon: Symbols.arrow_upward_rounded,
                    title: strings.priorityHigh,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The trackers of a torrent by tier, with what each last said.
class TorrentTrackers extends ConsumerWidget {
  /// Creates the tab.
  ///
  /// [item] the torrent.
  /// [details] its details, once fetched.
  const new({required this.item, required this.details, super.key});

  /// The torrent.
  final DownloadItem item;

  /// Its details, once fetched.
  final ItemDetails? details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final details = this.details;
    if (details is! TorrentDetails) return const DetailsLoading();
    final actions = DetailsActions(ref, context);
    final tiers = groupBy(details.trackers, (t) => t.tier);
    return ListView(
      padding: detailsTabPadding,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => unawaited(
                  ItemActions(ref, context).run([item.id], ReannounceItems.new),
                ),
                icon: const Icon(Symbols.campaign_rounded),
                label: Text(strings.actionReannounce),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => unawaited(actions.addTracker(item)),
              icon: const Icon(Symbols.add_rounded),
              label: Text(strings.addTracker),
            ),
          ],
        ),
        for (final MapEntry(key: tier, value: trackers) in tiers.entries) ...[
          Overline(
            strings.tier(tier + 1),
            note: trackers.every((t) => t.isBackup) ? strings.tierBackup : null,
          ),
          for (final tracker in trackers)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _TrackerCard(item: item, tracker: tracker),
            ),
        ],
      ],
    );
  }
}

class _TrackerCard extends ConsumerWidget {
  const new({required this.item, required this.tracker});

  final DownloadItem item;
  final TorrentTracker tracker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final now = ref.read(clockProvider)();
    final failed = tracker.lastAnnounceSucceeded == false;
    String count(int? value) => value == null ? '—' : formats.count(value);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(Radii.tile),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        crossAxisAlignment: .start,
        spacing: 8,
        children: [
          SelectableText(
            tracker.announce,
            style: PeercatTypography.mono.copyWith(color: colors.ink),
          ),
          Row(
            spacing: 8,
            children: [
              StatusPill(
                failed
                    ? strings.trackerFailing
                    : tracker.lastAnnounceSucceeded == true
                    ? strings.trackerWorking
                    : strings.probePending,
                icon: failed
                    ? Symbols.error_rounded
                    : Symbols.check_circle_rounded,
                iconColor: failed ? colors.bad : colors.good,
                tone: failed ? .error : .neutral,
              ),
              if (tracker.nextAnnounceAt case final next?)
                Text(
                  (failed ? strings.retryIn : strings.nextAnnounceIn)(
                    formats.duration(next.difference(now)),
                  ),
                  style: text.bodySmall!.copyWith(color: colors.muted),
                ),
            ],
          ),
          if (failed && tracker.lastAnnounceResult != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    tracker.lastAnnounceResult!,
                    style: text.bodySmall!.copyWith(color: colors.badText),
                  ),
                ),
                OutlinedButton(
                  onPressed: () => unawaited(
                    ItemActions(ref, context).run([
                      item.id,
                    ], (_) => RemoveTrackers(item.id, [tracker.id])),
                  ),
                  child: Text(strings.serverRemove),
                ),
              ],
            )
          else
            Row(
              children: [
                for (final (label, value) in [
                  (strings.factSeeders, count(tracker.seeders)),
                  (strings.factPeersGetting, count(tracker.leechers)),
                  (strings.trackerDownloads, count(tracker.downloads)),
                  (
                    strings.trackerLast,
                    tracker.lastAnnounceAt == null
                        ? '—'
                        : formats.time(tracker.lastAnnounceAt!),
                  ),
                ])
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          label,
                          style: text.bodySmall!.copyWith(
                            color: colors.muted,
                            fontSize: 11.5,
                          ),
                        ),
                        Text(
                          value,
                          style: text.bodyMedium!.copyWith(fontWeight: .w700),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The peers of a torrent, sortable by speed, progress or program.
class TorrentPeers extends StatefulWidget {
  /// Creates the tab.
  ///
  /// [item] the torrent.
  /// [details] its details, once fetched.
  const new({required this.item, required this.details, super.key});

  /// The torrent.
  final DownloadItem item;

  /// Its details, once fetched.
  final ItemDetails? details;

  @override
  State<TorrentPeers> createState() => _TorrentPeersState();
}

enum _PeerSort { speed, progress, client }

class _TorrentPeersState extends State<TorrentPeers> {
  _PeerSort _sort = .speed;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final details = widget.details;
    if (details is! TorrentDetails) return const DetailsLoading();
    final extras = widget.item.extras as TorrentExtras;
    final peers = [...details.peers]
      ..sort(switch (_sort) {
        .speed => (a, b) => (b.downloadRate + b.uploadRate).compareTo(
          a.downloadRate + a.uploadRate,
        ),
        .progress => (a, b) => b.progress.compareTo(a.progress),
        .client => (a, b) => a.client.compareTo(b.client),
      });
    return ListView(
      padding: detailsTabPadding,
      children: [
        Row(
          crossAxisAlignment: .end,
          spacing: 8,
          children: [
            Text('${peers.length}', style: text.displaySmall),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(
                  strings.peersSummary(
                    extras.peersSendingToUs,
                    extras.peersGettingFromUs,
                  ),
                  style: text.bodySmall!.copyWith(color: colors.muted),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            for (final (sort, label) in [
              (_PeerSort.speed, strings.sortPeersSpeed),
              (_PeerSort.progress, strings.sortProgress),
              (_PeerSort.client, strings.sortPeersClient),
            ])
              ChoiceChip(
                selected: _sort == sort,
                showCheckmark: true,
                label: Text(label),
                onSelected: (_) => setState(() => _sort = sort),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (peers.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              strings.peersEmpty,
              textAlign: .center,
              style: text.bodyMedium!.copyWith(color: colors.muted),
            ),
          )
        else
          GroupCard(
            children: [
              for (final peer in peers)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: .start,
                          spacing: 2,
                          children: [
                            Text(
                              peer.address,
                              style: PeercatTypography.mono.copyWith(
                                color: colors.ink,
                              ),
                            ),
                            Row(
                              spacing: 4,
                              children: [
                                Flexible(
                                  child: Text(
                                    peer.client,
                                    overflow: .ellipsis,
                                    style: text.bodySmall!.copyWith(
                                      color: colors.muted,
                                    ),
                                  ),
                                ),
                                if (peer.isEncrypted)
                                  Icon(
                                    Symbols.lock_rounded,
                                    size: 14,
                                    color: colors.ink2,
                                  ),
                                if (peer.isUtp)
                                  Icon(
                                    Symbols.bolt_rounded,
                                    size: 14,
                                    color: colors.ink2,
                                  ),
                                Icon(
                                  peer.isIncoming
                                      ? Symbols.call_received_rounded
                                      : Symbols.call_made_rounded,
                                  size: 14,
                                  color: colors.ink2,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 64,
                        child: Column(
                          crossAxisAlignment: .end,
                          spacing: 4,
                          children: [
                            Text(
                              formats.percent(peer.progress),
                              style: text.bodySmall!.copyWith(
                                fontWeight: .w700,
                              ),
                            ),
                            ProgressLine(
                              value: peer.progress,
                              color: colors.good,
                              track: colors.sunk,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 84,
                        child: Column(
                          crossAxisAlignment: .end,
                          children: [
                            Text(
                              peer.downloadRate > 0
                                  ? '↓${formats.speed(peer.downloadRate)}'
                                  : '—',
                              style: text.bodySmall!.copyWith(
                                fontWeight: .w700,
                              ),
                            ),
                            Text(
                              peer.uploadRate > 0
                                  ? '↑${formats.speed(peer.uploadRate)}'
                                  : '↑0',
                              style: text.bodySmall!.copyWith(
                                color: colors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// The options of a torrent; each change is sent at once.
class TorrentOptionsTab extends ConsumerWidget {
  /// Creates the tab.
  ///
  /// [item] the torrent.
  /// [details] its details, once fetched.
  const new({required this.item, required this.details, super.key});

  /// The torrent.
  final DownloadItem item;

  /// Its details, once fetched.
  final ItemDetails? details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = this.details;
    if (details is! TorrentDetails) return const DetailsLoading();
    return TorrentOptionsEditor(ids: [item.id], options: [details.options]);
  }
}

/// The options of one or several torrents; values that differ show as
/// mixed, and only changed options are sent.
class TorrentOptionsEditor extends ConsumerWidget {
  /// Creates the editor.
  ///
  /// [ids] the torrents.
  /// [options] their options.
  const new({required this.ids, required this.options, super.key});

  /// The torrents.
  final List<ItemId> ids;

  /// Their options.
  final List<TorrentOptions> options;

  T? _same<T>(T Function(TorrentOptions o) value) {
    final values = options.map(value).toSet();
    return values.length == 1 ? values.single : null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final formats = Formats.of(context);
    void send(SetTorrentOptions Function(List<ItemId> ids) command) =>
        unawaited(ItemActions(ref, context).run(ids, command));
    final downLimited = _same((o) => o.downloadLimited);
    final upLimited = _same((o) => o.uploadLimited);
    String speed(num value) => formats.speed(value.toInt());
    Widget limitRow({
      required IconData icon,
      required Color color,
      required String title,
      required bool? limited,
      required int? limit,
      required SetTorrentOptions Function(
        List<ItemId>, {
        bool? limited,
        int? limit,
      })
      command,
    }) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        spacing: 12,
        children: [
          Icon(icon, color: color, fill: 1),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                Text(
                  limited == null
                      ? strings.mixed
                      : limited
                      ? strings.ownLimit
                      : strings.noLimit,
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: colors.muted),
                ),
              ],
            ),
          ),
          AnimatedSwitcher(
            duration: motion(context, Motion.toggle),
            child: limited ?? false
                ? NumberStepper(
                    value: limit,
                    format: speed,
                    step: 500000,
                    min: 100000,
                    onChanged: (value) =>
                        send((ids) => command(ids, limit: value.toInt())),
                  )
                : Switch(
                    value: false,
                    onChanged: (_) =>
                        send((ids) => command(ids, limited: true)),
                  ),
          ),
          if (limited ?? false)
            IconButton(
              tooltip: strings.noLimit,
              onPressed: () => send((ids) => command(ids, limited: false)),
              icon: const Icon(Symbols.close_rounded),
            ),
        ],
      ),
    );
    final ratioMode = _same((o) => o.ratioMode);
    final idleMode = _same((o) => o.idleMode);
    final honors = _same((o) => o.honorsSessionLimits);
    return ListView(
      padding: detailsTabPadding,
      children: [
        Overline(strings.speedLimits),
        GroupCard(
          children: [
            limitRow(
              icon: Symbols.arrow_circle_down_rounded,
              color: colors.down,
              title: strings.factDownloadSpeed,
              limited: downLimited,
              limit: _same((o) => o.downloadLimit),
              command: (ids, {limited, limit}) => SetTorrentOptions(
                ids,
                downloadLimited: limited,
                downloadLimit: limit,
              ),
            ),
            limitRow(
              icon: Symbols.arrow_circle_up_rounded,
              color: colors.up,
              title: strings.factUploadSpeed,
              limited: upLimited,
              limit: _same((o) => o.uploadLimit),
              command: (ids, {limited, limit}) => SetTorrentOptions(
                ids,
                uploadLimited: limited,
                uploadLimit: limit,
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.dns_rounded),
              title: Text(strings.honorsSession),
              subtitle: Text(strings.honorsSessionHint),
              value: honors ?? true,
              onChanged: (value) => send(
                (ids) => SetTorrentOptions(ids, honorsSessionLimits: value),
              ),
            ),
          ],
        ),
        Overline(
          strings.ratioLimit,
          note: ratioMode == null ? strings.mixed : null,
        ),
        ChoiceTiles<SeedLimitMode>(
          selected: ratioMode,
          onSelected: (mode) =>
              send((ids) => SetTorrentOptions(ids, ratioMode: mode)),
          choices: [
            Choice(
              value: .global,
              icon: Symbols.dns_rounded,
              title: strings.modeGlobal,
              subtitle: strings.modeGlobalHint,
            ),
            Choice(
              value: .custom,
              icon: Symbols.tune_rounded,
              title: strings.modeCustom,
              subtitle: strings.modeCustomHint,
            ),
            Choice(
              value: .unlimited,
              icon: Symbols.all_inclusive_rounded,
              title: strings.modeUnlimited,
              subtitle: strings.modeUnlimitedRatioHint,
            ),
          ],
        ),
        if (ratioMode == .custom)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(child: Text(strings.factRatio)),
                NumberStepper(
                  value: _same((o) => o.ratioLimit),
                  format: (value) => formats.ratio(value.toDouble()),
                  step: 0.25,
                  onChanged: (value) => send(
                    (ids) =>
                        SetTorrentOptions(ids, ratioLimit: value.toDouble()),
                  ),
                ),
              ],
            ),
          ),
        Overline(
          strings.idleLimit,
          note: idleMode == null ? strings.mixed : null,
        ),
        ChoiceTiles<SeedLimitMode>(
          selected: idleMode,
          onSelected: (mode) =>
              send((ids) => SetTorrentOptions(ids, idleMode: mode)),
          choices: [
            Choice(
              value: .global,
              icon: Symbols.dns_rounded,
              title: strings.modeGlobal,
              subtitle: strings.modeGlobalHint,
            ),
            Choice(
              value: .custom,
              icon: Symbols.tune_rounded,
              title: strings.modeCustom,
              subtitle: strings.modeCustomHint,
            ),
            Choice(
              value: .unlimited,
              icon: Symbols.all_inclusive_rounded,
              title: strings.modeUnlimited,
              subtitle: strings.modeUnlimitedIdleHint,
            ),
          ],
        ),
        const SizedBox(height: 10),
        GroupCard(
          children: [
            if (idleMode == .custom)
              StepperRow(
                icon: Symbols.timer_off_rounded,
                title: strings.idleTime,
                stepper: NumberStepper(
                  value: _same((o) => o.idleLimit.inMinutes),
                  format: (value) =>
                      formats.duration(Duration(minutes: value.toInt())),
                  step: 5,
                  min: 1,
                  onChanged: (value) => send(
                    (ids) => SetTorrentOptions(
                      ids,
                      idleLimit: Duration(minutes: value.toInt()),
                    ),
                  ),
                ),
              ),
            StepperRow(
              icon: Symbols.groups_rounded,
              title: strings.factPeerLimit,
              stepper: NumberStepper(
                value: _same((o) => o.peerLimit),
                format: (value) => '$value',
                step: 5,
                min: 1,
                onChanged: (value) => send(
                  (ids) => SetTorrentOptions(ids, peerLimit: value.toInt()),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// What the details show until the first answer arrives.
class DetailsLoading extends StatelessWidget {
  /// Creates the placeholder.
  const new({super.key});

  @override
  Widget build(BuildContext context) => const Center(
    child: SizedBox.square(dimension: 28, child: CircularProgressIndicator()),
  );
}

// The soonest announce still to come among the torrent's trackers.
DateTime? _nextAnnounce(TorrentDetails? details, DateTime now) => details
    ?.trackers
    .map((tracker) => tracker.nextAnnounceAt)
    .nonNulls
    .where((at) => at.isAfter(now))
    .minOrNull;
