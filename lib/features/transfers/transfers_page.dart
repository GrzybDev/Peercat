import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/turtle_icon.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/dashboard/speed_figure.dart';
import 'package:peercat/features/details/details_page.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/filter_sheet.dart';
import 'package:peercat/features/transfers/transfer_list.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The transfers of every server in one list.
class TransfersPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final listing = ref.watch(listingProvider(null));
    final totals = ref.watch(totalsProvider);
    final filters = ref.watch(transferFilterProvider.select((f) => f.count));
    final shown = listing.ids.length;
    final subtitle = [
      if (filters > 0)
        '${strings.itemsOf(shown, listing.total)} · '
            '${strings.filtersOn(filters)}'
      else
        strings.itemCount(listing.total),
      '↓${formats.speed(totals.downloadRate)}',
      '↑${formats.speed(totals.uploadRate)}',
    ].join(' · ');
    return _TransfersFrame(
      scope: null,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Column(
          crossAxisAlignment: .start,
          children: [
            Text(strings.navTransfers),
            Text(
              subtitle,
              style: text.bodySmall!.copyWith(color: colors.muted),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: strings.sortAndView,
            onPressed: () => unawaited(showSortSheet(context)),
            icon: const Icon(Symbols.sort_rounded),
          ),
        ],
      ),
      header: [
        SearchRow(hint: strings.searchAll),
        const QuickFilters(),
      ],
    );
  }
}

/// One server's list, opened from its card, with its numbers and the
/// actions for the whole server.
class ServerPage extends ConsumerWidget {
  /// Creates the page.
  ///
  /// [id] the server profile's id.
  const new({required this.id, super.key});

  /// The server profile's id.
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final profile = ref.watch(
      profilesProvider.select((p) => p.firstWhereOrNull((p) => p.id == id)),
    );
    if (profile == null) return const Scaffold();
    final info = ref.watch(sessionProvider(id).select((s) => s.info));
    return _TransfersFrame(
      scope: id,
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.back,
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
          icon: const Icon(Symbols.arrow_back_rounded),
        ),
        titleSpacing: 0,
        title: Row(
          spacing: 10,
          children: [
            Monogram(profile, size: 30),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(
                    profile.name,
                    style: text.titleLarge!.copyWith(fontSize: 21),
                  ),
                  Text(
                    [
                      if (info != null)
                        '${programName(strings, info.kind)} ${info.version}',
                      if (info?.route case final route?)
                        Uri.tryParse(route)?.host ?? route,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: text.bodySmall!.copyWith(color: colors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: strings.sortAndView,
            onPressed: () => unawaited(showSortSheet(context)),
            icon: const Icon(Symbols.sort_rounded),
          ),
        ],
      ),
      header: [
        _ServerSummary(profile: profile),
        SearchRow(hint: strings.searchOn(profile.name)),
        QuickFilters(scope: id),
      ],
    );
  }
}

/// The list with its header and, on a desktop, the details panel beside it.
class _TransfersFrame extends ConsumerWidget {
  const new({required this.scope, required this.appBar, required this.header});

  final String? scope;
  final PreferredSizeWidget appBar;
  final List<Widget> header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = AppLayout.of(context);
    final focused = ref.watch(focusedItemProvider);
    final colors = PeercatColors.of(context);
    final list = Column(
      crossAxisAlignment: .stretch,
      children: [
        ...header,
        Divider(height: 1, thickness: 1, color: colors.line),
        Expanded(child: TransferList(scope: scope)),
      ],
    );
    final body = layout.isDesktop
        ? Row(
            crossAxisAlignment: .stretch,
            children: [
              SizedBox(width: layout == .wide ? 460 : 400, child: list),
              VerticalDivider(width: 1, thickness: 1, color: colors.line),
              Expanded(
                child: AnimatedSwitcher(
                  duration: motion(context, Motion.toggle),
                  child: focused == null
                      ? const _NoFocus()
                      : DetailsPage(
                          key: ValueKey(focused),
                          id: focused,
                          embedded: true,
                        ),
                ),
              ),
            ],
          )
        : list;
    return Scaffold(appBar: appBar, body: body);
  }
}

class _NoFocus extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return ColoredBox(
      color: colors.bg,
      child: Center(
        child: Icon(Symbols.swap_vert_rounded, size: 64, color: colors.line2),
      ),
    );
  }
}

/// The server's speeds, free space, active items and limit, with the
/// actions for the whole server.
class _ServerSummary extends ConsumerWidget {
  const new({required this.profile});

  final ServerProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final session = ref.watch(sessionProvider(profile.id));
    final stats = session.stats;
    final capabilities = session.info?.capabilities ?? const {};
    final active = session.items.values.where(isActive).length;
    final notifier = ref.read(sessionProvider(profile.id).notifier);
    Future<void> run(ClientCommand command) async {
      try {
        await notifier.execute(command);
      } on Object {
        // The session shows a failed connection by itself.
      }
    }

    final alternative = stats.alternativeSpeed ?? false;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.phoneMargin,
        0,
        Spacing.phoneMargin,
        12,
      ),
      child: Column(
        crossAxisAlignment: .start,
        spacing: 12,
        children: [
          Wrap(
            spacing: 16,
            children: [
              SpeedFigure(
                rate: stats.downloadRate,
                direction: .down,
                style: text.displaySmall!,
              ),
              if (stats.downloadsState == null)
                SpeedFigure(
                  rate: stats.uploadRate,
                  direction: .up,
                  style: text.displaySmall!,
                ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (stats.freeBytes case final free?)
                Chip(
                  avatar: const Icon(Symbols.hard_drive_rounded),
                  label: Text(strings.freeSpace(formats.bytes(free))),
                  visualDensity: .compact,
                ),
              Chip(
                avatar: const Icon(Symbols.bolt_rounded),
                label: Text(
                  '${strings.activeOf(active, session.items.length)} '
                  '${strings.sectionActive.toLowerCase()}',
                ),
                visualDensity: .compact,
              ),
              if (stats.uploadLimit case final limit?)
                Chip(
                  label: Text('${strings.limitUp} ${formats.speed(limit)}'),
                  visualDensity: .compact,
                ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              if (capabilities.contains(Capability.globalStartStop)) ...[
                _ServerAction(
                  icon: Symbols.play_arrow_rounded,
                  label: strings.startAll,
                  onTap: () => unawaited(run(const ControlDownloads(.start))),
                ),
                _ServerAction(
                  icon: Symbols.pause_rounded,
                  label: strings.stopAll,
                  onTap: () => unawaited(run(const ControlDownloads(.stop))),
                ),
              ],
              if (capabilities.contains(Capability.alternativeSpeed))
                _ServerAction(
                  turtle: true,
                  selected: alternative,
                  label: strings.turtleMode,
                  onTap: () => unawaited(
                    run(SetAlternativeSpeed(enabled: !alternative)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ServerAction extends StatelessWidget {
  const new({
    required this.label,
    required this.onTap,
    this.icon,
    this.turtle = false,
    this.selected = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool turtle;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final color = selected ? colors.onAccent : colors.accentText;
    return Expanded(
      child: Material(
        color: selected ? colors.accent : colors.accentSoft,
        borderRadius: BorderRadius.circular(Radii.button),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.button),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Column(
              spacing: 4,
              children: [
                if (turtle)
                  TurtleIcon(color: color)
                else
                  Icon(icon, color: color),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: .center,
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: color, fontWeight: .w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
