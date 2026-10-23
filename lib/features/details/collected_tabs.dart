import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/widgets/state_glyph.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/details/details_actions.dart';
import 'package:peercat/features/details/details_widgets.dart';
import 'package:peercat/features/details/torrent_tabs.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_actions.dart';
import 'package:peercat/features/transfers/item_presentation.dart';
import 'package:peercat/features/transfers/transfer_list.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The facts and actions of a package waiting in the link grabber for a
/// start: nothing has downloaded, so instead of progress it tells what a
/// start moves and what stays behind.
class CollectedOverview extends ConsumerWidget {
  /// Creates the tab.
  ///
  /// [item] the package.
  /// [details] its details, once fetched.
  /// [embedded] whether the details sit in a desktop panel.
  /// [dense] whether the facts stand side by side in sections, for the low
  /// panel under the desktop table, whose toolbar holds the actions.
  const new({
    required this.item,
    required this.details,
    required this.embedded,
    this.dense = false,
    super.key,
  });

  /// The package.
  final DownloadItem item;

  /// Its details, once fetched.
  final ItemDetails? details;

  /// Whether the details sit in a desktop panel.
  final bool embedded;

  /// Whether the facts stand side by side in sections.
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final extras = item.extras as PackageExtras;
    final links = extras.links;
    int count(LinkAvailability availability) =>
        links.where((link) => link.availability == availability).length;
    final actions = DetailsActions(ref, context);
    final enabled = links.any((link) => link.enabled);
    final look = ItemPresentation.of(
      item,
      strings: strings,
      formats: formats,
      colors: colors,
      now: ref.read(clockProvider)(),
      relativeDates: ref.watch(settingsProvider.select((s) => s.relativeDates)),
    );
    final empty = hasNothingToStart(item);
    final size = [
      if (item.sizeBytes case final size?)
        Fact(label: strings.factSize, value: formats.bytes(size)),
    ];
    final availability = Fact(
      label: strings.factAvailability,
      value: [
        strings.linksOnline(count(.online)),
        if (count(.offline) > 0) strings.linksGone(count(.offline)),
        if (count(.unknown) > 0) strings.linksUnknown(count(.unknown)),
      ].join(' · '),
    );
    final folder = Fact(
      label: strings.saveTo,
      value: item.savePath ?? '—',
      mono: true,
      wide: true,
      action: strings.move,
      onAction: () => unawaited(actions.move(item)),
    );
    final hosts = Fact(label: strings.hosts, value: extras.hosts.join(', '));
    final priority = Fact(
      label: strings.factPriority,
      value: priorityName(strings, extras.priority),
      action: strings.change,
      onAction: () =>
          unawaited(actions.packagePriority(item.id, extras.priority)),
    );
    final about = [
      priority,
      if (item.addedAt case final added?)
        Fact(label: strings.factAdded, value: formats.date(added)),
      if (extras.comment case final comment?)
        Fact(label: strings.factComment, value: comment, wide: true),
    ];
    return ListView(
      padding: detailsTabPadding,
      children: [
        Row(
          spacing: 12,
          children: [
            // The state's name stands beside the glyph.
            StateGlyph(
              look.glyphState,
              size: 28,
              style: look.styleOf(colors),
              label: look.glyphLabel,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(
                    look.label,
                    style: text.titleSmall!.copyWith(color: look.labelColor),
                  ),
                  Text(
                    empty
                        ? strings.linksAllGoneReason
                        : strings.startMoves(
                            strings.linksMoving(
                              count(.online) + count(.unknown),
                              links.length,
                            ),
                          ),
                    style: text.bodySmall!.copyWith(color: colors.ink2),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (dense)
          FactSections([
            (strings.sectionPackage, [...size, ...about]),
            (strings.tabLinks, [availability, hosts]),
            (strings.factLocation, [folder]),
          ], dense: true)
        else ...[
          Text(
            strings.collectedHint,
            style: text.bodyMedium!.copyWith(color: colors.ink2),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: .spaceAround,
            children: [
              CircleAction(
                icon: Symbols.play_arrow_rounded,
                label: strings.start,
                dimmed: empty,
                onTap: empty
                    ? () => ItemActions(
                        ref,
                        context,
                      ).explain(strings.linksAllGoneReason)
                    : () => unawaited(_start(ref, context)),
              ),
              CircleAction(
                icon: enabled
                    ? Symbols.toggle_off_rounded
                    : Symbols.toggle_on_rounded,
                label: enabled ? strings.disable : strings.enable,
                onTap: () => unawaited(
                  ItemActions(ref, context).run(
                    [item.id],
                    (_) => SetLinksEnabled([
                      for (final link in links) link.id,
                    ], enabled: !enabled),
                  ),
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
          FactGrid([...size, availability, folder, hosts, ...about]),
        ],
        const SizedBox(height: 14),
        RawStateBox(item.rawState),
      ],
    );
  }

  // The package leaves the link grabber, which closes a phone's page; a
  // desktop panel leaves its focus at once, but not for a start that waits
  // for a server that is away.
  Future<void> _start(WidgetRef ref, BuildContext context) async {
    final focus = ref.read(focusedItemProvider.notifier);
    if (await ItemActions(ref, context).start([item.id]) && embedded) {
      focus.focused = null;
    }
  }
}
