import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/dashboard/speed_figure.dart';
import 'package:peercat/features/details/details_actions.dart';
import 'package:peercat/features/details/details_widgets.dart';
import 'package:peercat/features/details/torrent_tabs.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_actions.dart';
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
