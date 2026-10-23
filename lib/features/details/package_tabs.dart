import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/state_style.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/app/widgets/state_glyph.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/attention/attention_tile.dart';
import 'package:peercat/features/dashboard/speed_figure.dart';
import 'package:peercat/features/details/details_actions.dart';
import 'package:peercat/features/details/details_widgets.dart';
import 'package:peercat/features/details/torrent_tabs.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_actions.dart';
import 'package:peercat/features/transfers/item_row.dart';
import 'package:peercat/l10n/app_localizations.dart';

List<HosterLink> _linksOf(DownloadItem item) => switch (item.extras) {
  PackageExtras(:final links) => links,
  TorrentExtras() => const [],
};

/// The numbers, actions and facts of a package of links.
class PackageOverview extends ConsumerWidget {
  /// Creates the tab.
  ///
  /// [item] the package.
  /// [details] its details, once fetched.
  const new({required this.item, required this.details, super.key});

  /// The package.
  final DownloadItem item;

  /// Its details, once fetched.
  final ItemDetails? details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final links = _linksOf(item);
    final extras = item.extras as PackageExtras;
    final actions = DetailsActions(ref, context);
    final running = isRunning(item.state);
    final size = item.sizeBytes ?? 0;
    final done = item.doneBytes ?? 0;
    return ListView(
      padding: detailsTabPadding,
      children: [
        ProgressHero(
          fraction: item.progress ?? 0,
          percentText: formats.percent,
          detail: size == 0 ? '' : formats.bytesOf(done, size),
          trailingLabel: item.eta == null
              ? null
              : strings.leftTime(formats.duration(item.eta!)),
          trailing: item.downloadRate > 0
              ? SpeedFigure(
                  rate: item.downloadRate,
                  direction: .down,
                  style: text.titleLarge!,
                )
              : null,
        ),
        const SizedBox(height: 10),
        _LinkBar(links: links),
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
              icon: Symbols.toggle_off_rounded,
              label: strings.disable,
              onTap: () => unawaited(
                ItemActions(ref, context).run(
                  [item.id],
                  (_) => SetLinksEnabled([
                    for (final l in links) l.id,
                  ], enabled: false),
                ),
              ),
            ),
            CircleAction(
              icon: Symbols.restart_alt_rounded,
              label: strings.reset,
              onTap: () => unawaited(
                ItemActions(ref, context).run([
                  item.id,
                ], (_) => ResetLinks([for (final l in links) l.id])),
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
        const SizedBox(height: 14),
        FactGrid([
          Fact(
            label: strings.saveTo,
            value: item.savePath ?? '—',
            mono: true,
            wide: true,
            action: strings.move,
            onAction: () => unawaited(actions.move(item)),
          ),
          Fact(label: strings.hosts, value: extras.hosts.join(', ')),
          Fact(
            label: strings.factPriority,
            value: priorityName(strings, extras.priority),
          ),
          Fact(label: strings.linkCountLabel, value: '${links.length}'),
          if (item.addedAt case final added?)
            Fact(label: strings.factAdded, value: formats.date(added)),
          if (extras.comment case final comment?)
            Fact(label: strings.factComment, value: comment, wide: true),
        ]),
        const SizedBox(height: 14),
        RawStateBox(item.rawState),
      ],
    );
  }
}

/// The package's progress split into its links: done, in progress and the
/// rest, each in proportion to its size.
class _LinkBar extends StatelessWidget {
  const new({required this.links});

  final List<HosterLink> links;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final total = links.fold<int>(0, (sum, l) => sum + (l.sizeBytes ?? 0));
    if (total == 0) return const SizedBox(height: 10);
    return SizedBox(
      height: 10,
      child: Row(
        spacing: 3,
        children: [
          for (final link in links)
            Expanded(
              flex: ((link.sizeBytes ?? 0) * 1000 / total).ceil().clamp(
                1,
                1000,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Radii.progress),
                child: Stack(
                  fit: .expand,
                  children: [
                    ColoredBox(color: colors.sunk),
                    FractionallySizedBox(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: link.sizeBytes == null || link.sizeBytes == 0
                          ? 0
                          : ((link.doneBytes ?? 0) / link.sizeBytes!).clamp(
                              0,
                              1,
                            ),
                      child: ColoredBox(
                        color: link.state == .finished
                            ? colors.good
                            : colors.down,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The links of a package, each with its own state and actions; those of a
/// package waiting for a start tell whether their files are there.
class PackageLinks extends ConsumerStatefulWidget {
  /// Creates the tab.
  ///
  /// [item] the package.
  /// [details] its details, once fetched.
  const new({required this.item, required this.details, super.key});

  /// The package.
  final DownloadItem item;

  /// Its details, once fetched.
  final ItemDetails? details;

  @override
  ConsumerState<PackageLinks> createState() => _PackageLinksState();
}

enum _LinkFilter { all, finished, waiting, available, unavailable, unknown }

class _PackageLinksState extends ConsumerState<PackageLinks> {
  _LinkFilter _filter = .all;
  ItemId? _open;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final details = widget.details;
    final links = switch (details) {
      PackageDetails(:final item) => _linksOf(item),
      _ => _linksOf(widget.item),
    };
    final waiting = links.where((l) => l.waitUntil != null).toList();
    bool waits(HosterLink link) =>
        link.state != .finished && link.state != .downloading;
    final collected = widget.item.state == .collected;
    final checking = switch (widget.item.extras) {
      PackageExtras(:final checking) => checking,
      TorrentExtras() => false,
    };
    bool has(HosterLink link, LinkAvailability availability) =>
        link.availability == availability;
    // Before a start the links differ only in whether their files are there.
    final filters = collected
        ? [
            (_LinkFilter.all, strings.allItems, links.length),
            (
              _LinkFilter.available,
              strings.filterAvailable,
              links.where((l) => has(l, .online)).length,
            ),
            (
              _LinkFilter.unavailable,
              strings.filterUnavailable,
              links.where((l) => has(l, .offline)).length,
            ),
            (
              _LinkFilter.unknown,
              strings.filterUnknown,
              links.where((l) => has(l, .unknown)).length,
            ),
          ]
        : [
            (_LinkFilter.all, strings.allItems, links.length),
            (
              _LinkFilter.finished,
              strings.filterFinished,
              links.where((l) => l.state == .finished).length,
            ),
            (
              _LinkFilter.waiting,
              strings.filterWaiting,
              links.where(waits).length,
            ),
          ];
    final filter = filters.any((f) => f.$1 == _filter)
        ? _filter
        : _LinkFilter.all;
    final shown = links.where(
      (link) => switch (filter) {
        .all => true,
        .finished => link.state == .finished,
        .waiting => waits(link),
        .available => has(link, .online),
        .unavailable => has(link, .offline),
        .unknown => has(link, .unknown),
      },
    );
    return ListView(
      padding: detailsTabPadding,
      children: [
        if (checking)
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(Radii.tile),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: strings.linksChecked(
                      links.where((l) => l.availability != .unknown).length,
                      links.length,
                    ),
                    style: const TextStyle(fontWeight: .w700),
                  ),
                  TextSpan(text: '  ${strings.checkingHint}'),
                ],
              ),
              style: text.bodySmall!.copyWith(color: colors.accentText),
            ),
          ),
        if (waiting.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: colors.attnSoft,
              borderRadius: BorderRadius.circular(Radii.tile),
            ),
            child: Row(
              spacing: 12,
              children: [
                CountdownChip(until: waiting.first.waitUntil!),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(
                        strings.stateWaitingForHost,
                        style: text.titleSmall!.copyWith(
                          color: colors.attnText,
                        ),
                      ),
                      Text(
                        strings.hostWaitHint(waiting.first.host ?? ''),
                        style: text.bodySmall!.copyWith(color: colors.attnText),
                      ),
                    ],
                  ),
                ),
                OutlinedButton(
                  onPressed: () => unawaited(
                    ItemActions(ref, context).run([
                      widget.item.id,
                    ], (_) => ForceLinks([for (final l in waiting) l.id])),
                  ),
                  child: Text(strings.force),
                ),
              ],
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final (value, label, count) in filters)
              if (count > 0 || value == .all || value == filter)
                ChoiceChip(
                  selected: filter == value,
                  showCheckmark: true,
                  label: Text('$label  $count'),
                  onSelected: (_) => setState(() => _filter = value),
                ),
          ],
        ),
        const SizedBox(height: 10),
        GroupCard(
          children: [
            for (final link in shown)
              _LinkRow(
                packageId: widget.item.id,
                link: link,
                collected: collected,
                checking: checking,
                open: _open == link.id,
                onTap: () =>
                    setState(() => _open = _open == link.id ? null : link.id),
              ),
          ],
        ),
      ],
    );
  }
}

class _LinkRow extends ConsumerWidget {
  const new({
    required this.packageId,
    required this.link,
    required this.collected,
    required this.checking,
    required this.open,
    required this.onTap,
  });

  final ItemId packageId;
  final HosterLink link;
  final bool collected;
  final bool checking;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final actions = ItemActions(ref, context);
    final offline = link.availability == .offline;
    final state = offline && !collected ? ItemState.error : link.state;
    final label = switch (state) {
      _ when collected => switch (link.availability) {
        .online => strings.linkOnline,
        .offline => strings.stateOffline,
        .unknown when checking => strings.linkChecking,
        .unknown => strings.linkCheckedLater,
      },
      .finished => strings.stateFinished,
      .downloading => formats.percent(
        (link.doneBytes ?? 0) / (link.sizeBytes ?? 1).clamp(1, 1 << 62),
      ),
      .waitingForHost when link.waitUntil != null => strings.waitsFor(
        formats.countdown(
          link.waitUntil!.difference(ref.read(clockProvider)()),
        ),
      ),
      .error when link.availability == .offline => strings.stateOffline,
      .error => link.errorText ?? strings.stateError,
      .stopped => strings.disabled,
      _ => strings.stateQueued,
    };
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              spacing: 10,
              children: [
                StateGlyph(
                  state,
                  size: 26,
                  style: collected && offline
                      ? StateStyle.offline(colors)
                      : null,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    spacing: 2,
                    children: [
                      Text(
                        link.name,
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: text.bodyMedium!.copyWith(
                          fontWeight: .w600,
                          decoration: link.enabled
                              ? null
                              : TextDecoration.lineThrough,
                          color: link.enabled ? colors.ink : colors.muted,
                        ),
                      ),
                      Text(
                        [
                          ?link.host,
                          if (link.sizeBytes case final size?)
                            formats.bytes(size),
                          label,
                          if (collected && !link.enabled) strings.disabled,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: text.bodySmall!.copyWith(color: colors.muted),
                      ),
                    ],
                  ),
                ),
                if (link.downloadRate > 0)
                  Text(formats.speed(link.downloadRate), style: text.bodySmall),
                Icon(
                  open
                      ? Symbols.expand_less_rounded
                      : Symbols.expand_more_rounded,
                ),
              ],
            ),
          ),
        ),
        MotionSize(
          duration: Motion.toggle,
          child: !open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(48, 0, 12, 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: .center,
                    children: [
                      FilterChip(
                        selected: link.enabled,
                        showCheckmark: true,
                        label: Text(strings.enabled),
                        onSelected: (enabled) => unawaited(
                          actions.run(
                            [packageId],
                            (_) => SetLinksEnabled([link.id], enabled: enabled),
                          ),
                        ),
                      ),
                      if (collected)
                        ActionChip(
                          avatar: const Icon(Symbols.low_priority_rounded),
                          label: Text(
                            '${strings.priority}: '
                            '${priorityName(strings, link.priority)}',
                          ),
                          onPressed: () => unawaited(
                            DetailsActions(
                              ref,
                              context,
                            ).linkPriority(packageId, link),
                          ),
                        ),
                      // Nothing downloads before a start, so there is
                      // nothing to reset or force.
                      if (!collected) ...[
                        ActionChip(
                          avatar: const Icon(Symbols.restart_alt_rounded),
                          label: Text(strings.reset),
                          onPressed: () => unawaited(
                            actions.run([
                              packageId,
                            ], (_) => ResetLinks([link.id])),
                          ),
                        ),
                        ActionChip(
                          avatar: const Icon(Symbols.fast_forward_rounded),
                          label: Text(strings.force),
                          onPressed: () => unawaited(
                            actions.run([
                              packageId,
                            ], (_) => ForceLinks([link.id])),
                          ),
                        ),
                      ],
                      if (link.url case final url?)
                        ActionChip(
                          avatar: const Icon(Symbols.content_copy_rounded),
                          label: Text(strings.copyAddress),
                          onPressed: () => unawaited(
                            actions.copy(url, strings.addressCopied),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// The archives of a package with the state of each part, and a pending
/// question about them.
class PackageExtraction extends ConsumerWidget {
  /// Creates the tab.
  ///
  /// [item] the package.
  /// [details] its details, once fetched.
  const new({required this.item, required this.details, super.key});

  /// The package.
  final DownloadItem item;

  /// Its details, once fetched.
  final ItemDetails? details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final details = this.details;
    if (details is! PackageDetails) return const DetailsLoading();
    final dialogs = ref
        .watch(attentionProvider)
        .whereType<DialogEntry>()
        .where((entry) => entry.server.id == item.id.serverId);
    return ListView(
      padding: detailsTabPadding,
      children: [
        if (item.state == .extracting && dialogs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AttentionTile(entry: dialogs.first),
          ),
        if (details.archives.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              strings.noArchives,
              textAlign: .center,
              style: text.bodyMedium!.copyWith(color: colors.muted),
            ),
          ),
        for (final archive in details.archives) ...[
          GroupCard(
            children: [
              ListTile(
                leading: const Icon(Symbols.inventory_2_rounded),
                title: Text(
                  archive.name,
                  style: PeercatTypography.mono.copyWith(color: colors.ink),
                ),
                subtitle: Text(
                  '${extractionName(strings, archive.state)} · '
                  '${strings.partCount(archive.parts.length)}',
                ),
              ),
              for (final MapEntry(key: name, value: part)
                  in archive.parts.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          style: PeercatTypography.mono.copyWith(
                            fontSize: 12,
                            color: colors.ink2,
                          ),
                        ),
                      ),
                      Icon(
                        switch (part) {
                          .complete => Symbols.check_circle_rounded,
                          .incomplete => Symbols.downloading_rounded,
                          .missing => Symbols.remove_circle_rounded,
                        },
                        size: 16,
                        fill: 1,
                        color: switch (part) {
                          .complete => colors.good,
                          .incomplete => colors.ink2,
                          .missing => colors.bad,
                        },
                      ),
                      const SizedBox(width: 4),
                      Text(switch (part) {
                        .complete => strings.partComplete,
                        .incomplete => strings.partIncomplete,
                        .missing => strings.partMissing,
                      }, style: text.bodySmall!.copyWith(fontWeight: .w600)),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

/// The name of where unpacking stands.
///
/// [strings] the texts of the user's language.
/// [state] where unpacking stands.
String extractionName(AppLocalizations strings, ExtractionState state) =>
    switch (state) {
      .pending => strings.extractionPending,
      .queued => strings.stateQueued,
      .running => strings.stateExtracting,
      .succeeded => strings.extractionDone,
      .wrongPassword => strings.extractionWrongPassword,
      .failed => strings.stateError,
    };
