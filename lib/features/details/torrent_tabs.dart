import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/live_values.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/details/details_actions.dart';
import 'package:peercat/features/details/details_widgets.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_actions.dart';
import 'package:peercat/features/transfers/item_presentation.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The numbers, actions and facts of a torrent.
class TorrentOverview extends ConsumerWidget {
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
    );
    final options = details?.options;
    return ListView(
      padding: detailsTabPadding,
      children: [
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
                    (strings.factDownloadSpeed, item.downloadRate, colors.down),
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
        Overline(strings.sectionTransfer),
        FactGrid([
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
            label: strings.factPeersGetting,
            value: '${extras.peersGettingFromUs}',
            note: details?.swarmLeechers == null
                ? null
                : strings.ofTotal(formats.count(details!.swarmLeechers!)),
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
              label: strings.factAvailability,
              value: size == 0
                  ? '—'
                  : formats.percent(
                      ((done + details.availableBytes) / size).clamp(0, 1),
                    ),
            ),
            Fact(
              label: strings.factPeerLimit,
              value: '${details.options.peerLimit}',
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
        ]),
        Overline(strings.sectionTorrent),
        FactGrid([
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
            label: strings.factLastActive,
            value: extras.lastActiveAt == null
                ? '—'
                : formats.ago(extras.lastActiveAt!, now),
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
        ]),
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
