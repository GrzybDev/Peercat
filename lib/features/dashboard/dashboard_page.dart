import 'dart:async';

import 'package:animations/animations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/cat_logo.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/app/widgets/state_glyph.dart';
import 'package:peercat/app/widgets/turtle_icon.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/attention/attention_tile.dart';
import 'package:peercat/features/dashboard/customize_sheet.dart';
import 'package:peercat/features/dashboard/first_run.dart';
import 'package:peercat/features/dashboard/server_card.dart';
import 'package:peercat/features/dashboard/speed_figure.dart';
import 'package:peercat/features/details/details_page.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/servers/server_wizard.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/stats/limits_sheet.dart';
import 'package:peercat/features/stats/speed_chart.dart';
import 'package:peercat/features/transfers/item_row.dart';
import 'package:peercat/features/transfers/transfer_list.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat_ads/peercat_ads.dart';

/// The start screen: what happens now on every server.
class DashboardPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final empty = ref.watch(profilesProvider.select((p) => p.isEmpty));
    if (empty) {
      return Scaffold(
        appBar: AppBar(
          titleSpacing: Spacing.phoneMargin,
          title: Row(
            spacing: 10,
            children: [const CatLogo(size: 30), Text(strings.appTitle)],
          ),
        ),
        body: FirstRun(onTryDemo: () => addDemoServers(ref, strings)),
      );
    }
    return AppLayout.of(context).isDesktop
        ? const _DesktopDashboard()
        : const _PhoneDashboard();
  }
}

class _PhoneDashboard extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_PhoneDashboard> createState() => _PhoneDashboardState();
}

class _PhoneDashboardState extends ConsumerState<_PhoneDashboard> {
  // Past this offset the chart has scrolled away and the bar shows the speeds.
  static const _collapseAt = 260.0;
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final single = ref.watch(profilesProvider.select((p) => p.length == 1));
    final sections = [
      for (final section in settings.sections)
        if (!settings.hiddenSections.contains(section) &&
            !(single && section == .servers))
          section,
    ];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: Spacing.phoneMargin,
        title: Row(
          spacing: 10,
          children: [
            const CatLogo(size: 30),
            Text(strings.navDashboard),
            const SizedBox(width: 4),
            Expanded(
              child: AnimatedSwitcher(
                duration: motion(context, Motion.toggle),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, 0.4),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: _collapsed
                    ? const _CompactSpeeds(key: ValueKey('speeds'))
                    : const Align(
                        key: ValueKey('state'),
                        alignment: AlignmentDirectional.centerStart,
                        child: ConnectedPill(),
                      ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: strings.search,
            onPressed: () => context.go('/transfers'),
            icon: const Icon(Symbols.search_rounded),
          ),
          PopupMenuButton<VoidCallback>(
            icon: const Icon(Symbols.more_vert_rounded),
            onSelected: (action) => action(),
            itemBuilder: (context) => [
              PopupMenuItem(
                value: () => unawaited(showCustomizeSheet(context)),
                child: Text(strings.customizeDashboard),
              ),
              PopupMenuItem(
                value: () => context.go('/settings'),
                child: Text(strings.navSettings),
              ),
            ],
          ),
        ],
      ),
      body: NotificationListener<ScrollUpdateNotification>(
        onNotification: (notification) {
          final collapsed = notification.metrics.pixels > _collapseAt;
          if (collapsed != _collapsed) setState(() => _collapsed = collapsed);
          return false;
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            Spacing.phoneMargin,
            0,
            Spacing.phoneMargin,
            24,
          ),
          children: [
            const _UnreachableBanners(),
            for (final section in sections)
              switch (section) {
                .speed =>
                  single ? const _SingleServerHeader() : const _SpeedSection(),
                .attention => const _AttentionSection(),
                .active => const _ActiveSection(),
                .servers => const _ServersSection(),
                .finished => const _FinishedSection(),
                .quickAdd => const _QuickAdd(),
              },
            const AdSlot(placement: .dashboard),
          ],
        ),
      ),
    );
  }
}

/// "3 of 3 connected" with a green check, or a cloud when one is missing.
class ConnectedPill extends ConsumerWidget {
  /// Creates the pill.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final totals = ref.watch(totalsProvider);
    final all = totals.connected == totals.servers;
    return StatusPill(
      totals.servers == 1 && all
          ? strings.statusConnected
          : strings.connectedOf(totals.connected, totals.servers),
      shortLabel: strings.connectedShort(totals.connected, totals.servers),
      icon: all ? Symbols.check_circle_rounded : Symbols.cloud_off_rounded,
      iconColor: all ? colors.good : colors.bad,
      tone: all ? .neutral : .error,
    );
  }
}

class _CompactSpeeds extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final totals = ref.watch(totalsProvider);
    final style = text.titleMedium!.copyWith(fontSize: 18);
    // The bar's actions leave a narrow phone little room.
    return FittedBox(
      fit: .scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        mainAxisSize: .min,
        spacing: 8,
        children: [
          SpeedFigure(
            rate: totals.downloadRate,
            direction: .down,
            style: style,
          ),
          SpeedFigure(rate: totals.uploadRate, direction: .up, style: style),
        ],
      ),
    );
  }
}

/// F12.2: a banner above the rest for each server that stopped answering;
/// the other servers keep working below it.
class _UnreachableBanners extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final lost = [
      for (final (profile, session) in ref.watch(allSessionsProvider))
        if (session.phase == .retrying) (profile, session),
    ];
    final now = ref.read(clockProvider)();
    return MotionSize(
      duration: Motion.toggle,
      child: Column(
        children: [
          for (final (profile, session) in lost)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              decoration: BoxDecoration(
                color: colors.badSoft,
                borderRadius: BorderRadius.circular(Radii.tile),
              ),
              child: Row(
                spacing: 12,
                children: [
                  Icon(Symbols.cloud_off_rounded, color: colors.badText),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          strings.serverUnreachable(profile.name),
                          style: text.titleSmall!.copyWith(
                            color: colors.badText,
                          ),
                        ),
                        Text(
                          strings.retryingIn(
                            session.updatedAt == null
                                ? '—'
                                : formats.time(session.updatedAt!),
                            session.retryAt == null
                                ? 0
                                : session.retryAt!
                                      .difference(now)
                                      .inSeconds
                                      .clamp(0, 999),
                          ),
                          style: text.bodySmall!.copyWith(
                            color: colors.badText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    onPressed: ref
                        .read(sessionProvider(profile.id).notifier)
                        .retryNow,
                    child: Text(strings.tryNow),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A field for a link right on the dashboard; what it takes opens in the
/// add page.
class _QuickAdd extends StatefulWidget {
  const new();

  @override
  State<_QuickAdd> createState() => _QuickAddState();
}

class _QuickAddState extends State<_QuickAdd> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _open() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    _text.clear();
    unawaited(context.push('/add', extra: text));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SectionHeader(strings.sectionQuickAdd, opens: false),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: TextField(
                controller: _text,
                onSubmitted: (_) => _open(),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Symbols.link_rounded),
                  hintText: strings.quickAddHint,
                ),
              ),
            ),
            IconButton.filled(
              tooltip: strings.navAdd,
              onPressed: _open,
              icon: const Icon(Symbols.arrow_forward_rounded),
            ),
          ],
        ),
      ],
    );
  }
}

class _SpeedSection extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final totals = ref.watch(totalsProvider);
    final histories = [
      for (final profile in ref.watch(profilesProvider))
        ref.watch(speedHistoryProvider(profile.id)),
    ];
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${strings.serverCount(totals.servers)} · '
                '${strings.activeCount(totals.active)}',
                style: text.bodySmall!.copyWith(
                  color: colors.ink2,
                  fontWeight: .w600,
                ),
              ),
            ),
            const _Legend(),
          ],
        ),
        const SizedBox(height: 4),
        GestureDetector(
          onTap: () => unawaited(showLimitsSheet(context)),
          child: Wrap(
            spacing: 18,
            crossAxisAlignment: .end,
            children: [
              SpeedFigure(
                rate: totals.downloadRate,
                direction: .down,
                style: text.displayLarge!,
              ),
              SpeedFigure(
                rate: totals.uploadRate,
                direction: .up,
                style: text.displayMedium!.copyWith(fontSize: 34),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 132,
          child: GestureDetector(
            onTap: () => context.go('/stats'),
            child: SpeedChart(histories: histories),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final style = Theme.of(context).textTheme.bodySmall!
        .copyWith(color: colors.muted);
    Widget key(Color color, String label) => Row(
      mainAxisSize: .min,
      spacing: 5,
      children: [
        Container(
          width: 12,
          height: 3,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Text(label, style: style),
      ],
    );
    return Wrap(
      spacing: 10,
      children: [
        key(colors.down, strings.legendDownload),
        key(colors.up, strings.legendUpload),
      ],
    );
  }
}

/// With one server, its card joins the header.
class _SingleServerHeader extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final profile = ref.watch(profilesProvider).first;
    final session = ref.watch(sessionProvider(profile.id));
    final info = session.info;
    final stats = session.stats;
    final active = session.items.values.where(isActive).length;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        InkWell(
          onTap: () => context.go('/server/${profile.id}'),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              spacing: 6,
              children: [
                Monogram(profile),
                Expanded(
                  child: Text(
                    [
                      profile.name,
                      if (info != null) programVersion(strings, info),
                    ].join(' · '),
                    style: text.bodySmall!.copyWith(
                      fontWeight: .w700,
                      color: colors.ink2,
                    ),
                  ),
                ),
                const Icon(Symbols.chevron_right_rounded),
              ],
            ),
          ),
        ),
        Wrap(
          spacing: 18,
          crossAxisAlignment: .end,
          children: [
            SpeedFigure(
              rate: stats.downloadRate,
              direction: .down,
              style: text.displayLarge!,
            ),
            SpeedFigure(
              rate: stats.uploadRate,
              direction: .up,
              style: text.displayMedium!.copyWith(fontSize: 34),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 132,
          child: SpeedChart(
            histories: [ref.watch(speedHistoryProvider(profile.id))],
            uploadLimit: stats.uploadLimit,
          ),
        ),
        const SizedBox(height: 10),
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
              label: Text(strings.activeOfItems(active, session.items.length)),
              visualDensity: .compact,
            ),
            if (stats.alternativeSpeed case final alternative?)
              ActionChip(
                avatar: const TurtleIcon(),
                label: Text(
                  '${strings.turtleMode} '
                  '${alternative ? strings.turtleOn : strings.turtleOff}',
                ),
                visualDensity: .compact,
                onPressed: () => unawaited(
                  ref
                      .read(sessionProvider(profile.id).notifier)
                      .execute(SetAlternativeSpeed(enabled: !alternative)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}

class _AttentionSection extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final entries = ref.watch(attentionProvider);
    return MotionSize(
      duration: Motion.toggle,
      alignment: Alignment.topCenter,
      child: entries.isEmpty
          ? const SizedBox(width: double.infinity)
          : Column(
              crossAxisAlignment: .stretch,
              children: [
                SectionHeader(
                  strings.sectionAttention,
                  count: entries.length,
                  urgent: true,
                  action: strings.seeAll,
                  onAction: () => context.go('/attention'),
                ),
                AnimatedSwitcher(
                  duration: motion(context, Motion.toggle),
                  child: AttentionTile(
                    key: ValueKey(entries.first.key),
                    entry: entries.first,
                  ),
                ),
                if (entries.length > 1)
                  InkWell(
                    onTap: () => context.go('/attention'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 6,
                      ),
                      child: Row(
                        spacing: 8,
                        children: [
                          Icon(
                            Symbols.more_horiz_rounded,
                            size: 18,
                            color: colors.muted,
                          ),
                          Expanded(
                            child: Text(
                              strings.moreAttention(
                                entries.length - 1,
                                attentionKinds(entries.skip(1), strings),
                              ),
                              style: Theme.of(context).textTheme.bodySmall!
                                  .copyWith(color: colors.ink2),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
              ],
            ),
    );
  }
}

class _ActiveSection extends ConsumerWidget {
  const new({this.limit = 3, this.dense = false});

  final int limit;
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final ids = ref.watch(activeItemsProvider(null)).ids.toList();
    final servers = ref.watch(profilesProvider.select((p) => p.length));
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SectionHeader(
          strings.sectionActive,
          count: ids.length,
          action: dense ? strings.allTransfers : strings.navTransfers,
          onAction: () => context.go('/transfers'),
        ),
        if (ids.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              strings.nothingActive,
              style: text.bodyMedium!.copyWith(color: colors.muted),
            ),
          )
        else
          GroupCard(
            children: [
              for (final id in ids.take(limit))
                _DashboardRow(id: id, showServer: servers > 1),
            ],
          ),
        const SizedBox(height: 6),
      ],
    );
  }
}

/// A row of the dashboard that opens the item's details: as a page on a
/// phone, in the transfer list's panel on a desktop.
class _DashboardRow extends ConsumerWidget {
  const new({required this.id, required this.showServer});

  final ItemId id;
  final bool showServer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PeercatColors.of(context);
    if (AppLayout.of(context).isDesktop) {
      return ItemRow(
        id,
        showServer: showServer,
        onTap: () {
          ref.read(focusedItemProvider.notifier).focused = id;
          context.go('/transfers');
        },
      );
    }
    return OpenContainer<void>(
      tappable: false,
      closedElevation: 0,
      openElevation: 0,
      closedColor: colors.surface,
      openColor: colors.bg,
      middleColor: colors.surface,
      closedShape: const RoundedRectangleBorder(),
      transitionDuration: motion(context, Motion.sheetIn),
      useRootNavigator: true,
      closedBuilder: (context, open) =>
          ItemRow(id, showServer: showServer, onTap: open),
      openBuilder: (context, _) => DetailsPage(id: id),
    );
  }
}

class _ServersSection extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_ServersSection> createState() => _ServersSectionState();
}

class _ServersSectionState extends ConsumerState<_ServersSection> {
  final _pages = PageController(viewportFraction: 0.88);
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final profiles = ref.watch(profilesProvider);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SectionHeader(
          strings.sectionServers,
          count: profiles.length,
          action: strings.manage,
          onAction: () => context.go('/servers'),
        ),
        SizedBox(
          height: 254,
          child: PageView.builder(
            controller: _pages,
            padEnds: false,
            itemCount: profiles.length,
            onPageChanged: (page) => setState(() => _page = page),
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(right: 10),
              child: ServerCard(profiles[index]),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: .center,
          spacing: 6,
          children: [
            for (var index = 0; index < profiles.length; index++)
              AnimatedContainer(
                duration: motion(context, Motion.toggle),
                width: index == _page ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: index == _page ? colors.ink2 : colors.line2,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}

class _FinishedSection extends ConsumerWidget {
  const new({this.dense = false});

  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final since = ref.watch(lastVisitProvider);
    final now = ref.read(clockProvider)();
    final profiles = {for (final p in ref.watch(profilesProvider)) p.id: p};
    final finished = [
      for (final (_, session) in ref.watch(allSessionsProvider))
        for (final item in session.items.values)
          if (item.finishedAt case final at?
              when since == null || at.isAfter(since))
            item,
    ]..sort((a, b) => b.finishedAt!.compareTo(a.finishedAt!));
    if (finished.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SectionHeader(
          strings.sectionFinished,
          subtitle: since == null
              ? null
              : strings.since(formats.ago(since, now)),
          action: strings.clear,
          opens: false,
          onAction: () => ref.read(lastVisitProvider.notifier).clear(now),
        ),
        GroupCard(
          children: [
            for (final item in finished.take(dense ? 3 : 5))
              ListTile(
                dense: dense,
                leading: StateGlyph(.finished, size: dense ? 24 : 32),
                title: Text(
                  item.name,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: text.titleSmall,
                ),
                subtitle: Row(
                  spacing: 5,
                  children: [
                    if (profiles[item.id.serverId] case final profile?)
                      Monogram(profile),
                    Flexible(
                      child: Text(
                        [
                          ?profiles[item.id.serverId]?.name,
                          if (item.sizeBytes case final size?)
                            formats.bytes(size),
                          formats.moment(
                            item.finishedAt!,
                            now,
                            relative: ref.watch(
                              settingsProvider.select((s) => s.relativeDates),
                            ),
                          ),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: .ellipsis,
                      ),
                    ),
                  ],
                ),
                trailing: Icon(
                  Symbols.chevron_right_rounded,
                  color: colors.muted,
                ),
                onTap: () {
                  ref.read(focusedItemProvider.notifier).focused = item.id;
                  context.go('/server/${item.id.serverId}');
                },
              ),
          ],
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}

/// The dashboard as a grid of cards on a desktop, two columns when the window
/// is compact.
class _DesktopDashboard extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PeercatColors.of(context);
    final wide = AppLayout.of(context) == .wide;
    final settings = ref.watch(settingsProvider);
    bool shown(DashboardSection section) =>
        !settings.hiddenSections.contains(section);
    final profiles = ref.watch(profilesProvider);
    Widget card(Widget child) => Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(Radii.group),
        border: Border.all(color: colors.line),
      ),
      child: child,
    );
    return Scaffold(
      body: Column(
        children: [
          const _DesktopHeader(),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                Spacing.desktopMargin,
                0,
                Spacing.desktopMargin,
                Spacing.desktopMargin,
              ),
              child: Row(
                crossAxisAlignment: .start,
                spacing: Spacing.cardGap,
                children: [
                  Expanded(
                    flex: wide ? 2 : 1,
                    child: Column(
                      crossAxisAlignment: .stretch,
                      spacing: Spacing.cardGap,
                      children: [
                        const _UnreachableBanners(),
                        if (shown(.speed)) card(const _DesktopSpeedCard()),
                        if (shown(.active))
                          card(
                            _ActiveSection(limit: wide ? 4 : 3, dense: true),
                          ),
                        if (shown(.servers) && profiles.length > 1)
                          Wrap(
                            spacing: Spacing.cardGap,
                            runSpacing: Spacing.cardGap,
                            children: [
                              for (final profile in profiles)
                                SizedBox(
                                  width: wide ? 280 : 250,
                                  child: ServerCard(profile, compact: !wide),
                                ),
                            ],
                          ),
                        const AdSlot(placement: .dashboard),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .stretch,
                      spacing: Spacing.cardGap,
                      children: [
                        card(const _DesktopAttention()),
                        if (shown(.finished))
                          card(const _FinishedSection(dense: true)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const DesktopStatusBar(),
        ],
      ),
    );
  }
}

class _DesktopHeader extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final sessions = ref.watch(allSessionsProvider);
    final turtles = [
      for (final (profile, session) in sessions)
        if (session.info?.capabilities.contains(Capability.alternativeSpeed) ??
            false)
          (profile, session.stats.alternativeSpeed ?? false),
    ];
    final allTurtle = turtles.isNotEmpty && turtles.every((t) => t.$2);
    // A compact window keeps only the search, the slow mode and adding.
    final wide = AppLayout.of(context) == .wide;
    Future<void> each(ClientCommand Function(SessionState s) command) async {
      for (final (profile, session) in sessions) {
        if (!session.isConnected) continue;
        try {
          await ref
              .read(sessionProvider(profile.id).notifier)
              .execute(command(session));
        } on Object {
          // A server that refuses shows it in its own state.
        }
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.desktopMargin,
        12,
        Spacing.desktopMargin,
        12,
      ),
      child: Row(
        spacing: 10,
        children: [
          Text(strings.navDashboard, style: text.titleLarge),
          const Spacer(),
          if (!wide)
            IconButton(
              tooltip: strings.search,
              onPressed: () => context.go('/transfers'),
              icon: const Icon(Symbols.search_rounded),
            )
          else
            SizedBox(
              width: 300,
              child: TextField(
                readOnly: true,
                onTap: () => context.go('/transfers'),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: strings.searchAll,
                  prefixIcon: const Icon(Symbols.search_rounded, size: 18),
                  suffixIcon: const Padding(
                    padding: EdgeInsets.all(8),
                    child: KeyCap('Ctrl+F'),
                  ),
                  suffixIconConstraints: const BoxConstraints(),
                  fillColor: colors.surface,
                ),
              ),
            ),
          if (wide)
            OutlinedButton.icon(
              onPressed: () =>
                  unawaited(each((_) => const ControlDownloads(.stop))),
              icon: const Icon(Symbols.pause_rounded),
              label: Text(strings.pauseAll),
            ),
          if (turtles.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () => unawaited(
                each((_) => SetAlternativeSpeed(enabled: !allTurtle)),
              ),
              icon: TurtleIcon(
                size: 18,
                color: allTurtle ? colors.accent : null,
              ),
              label: Row(
                mainAxisSize: .min,
                spacing: 8,
                children: [
                  if (wide) Text(strings.turtleMode),
                  const KeyCap('F8'),
                ],
              ),
            ),
          FilledButton.icon(
            onPressed: () => context.push('/add'),
            icon: const Icon(Symbols.add_rounded),
            label: Row(
              mainAxisSize: .min,
              spacing: 8,
              children: [
                Text(strings.navAdd),
                const KeyCap('Ins', inverse: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopSpeedCard extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_DesktopSpeedCard> createState() => _DesktopSpeedCardState();
}

class _DesktopSpeedCardState extends ConsumerState<_DesktopSpeedCard> {
  Duration _span = const Duration(minutes: 10);

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final totals = ref.watch(totalsProvider);
    final sessions = ref.watch(allSessionsProvider);
    final histories = [
      for (final (profile, _) in sessions)
        ref.watch(speedHistoryProvider(profile.id)),
    ];
    // A compact window keeps two ranges and leaves the legend out.
    final wide = AppLayout.of(context) == .wide;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Row(
          spacing: 14,
          children: [
            if (wide) ...[
              Text(strings.sectionSpeed, style: text.titleMedium),
              // Bounded, the legend wraps instead of pushing the ranges out.
              const Expanded(child: _Legend()),
            ] else
              const Spacer(),
            SegmentedButton<Duration>(
              showSelectedIcon: false,
              segments: [
                for (final span in [
                  if (wide) const Duration(minutes: 2),
                  const Duration(minutes: 10),
                  const Duration(hours: 1),
                  if (wide) const Duration(hours: 24),
                ])
                  ButtonSegment(
                    value: span,
                    label: Text(spanLabel(strings, span)),
                  ),
              ],
              selected: {_span},
              onSelectionChanged: (value) =>
                  setState(() => _span = value.single),
            ),
          ],
        ),
        Row(
          crossAxisAlignment: .start,
          children: [
            Expanded(
              child: Wrap(
                spacing: 18,
                crossAxisAlignment: .end,
                children: [
                  SpeedFigure(
                    rate: totals.downloadRate,
                    direction: .down,
                    style: text.displayLarge!,
                  ),
                  SpeedFigure(
                    rate: totals.uploadRate,
                    direction: .up,
                    style: text.displayMedium!.copyWith(fontSize: 34),
                  ),
                ],
              ),
            ),
            if (wide)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Table(
                  defaultColumnWidth: const IntrinsicColumnWidth(),
                  children: [
                    for (final (profile, session) in sessions)
                      _speedRow(context, profile, session.stats),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 150,
          child: SpeedChart(histories: histories, span: _span, scrub: true),
        ),
      ],
    );
  }
}

TableRow _speedRow(
  BuildContext context,
  ServerProfile profile,
  ServerStats stats,
) {
  final colors = PeercatColors.of(context);
  final formats = Formats.of(context);
  final style = Theme.of(context).textTheme.bodySmall!;
  final muted = style.copyWith(color: colors.ink2);
  // JDownloader does not upload, so its column stays empty.
  final up = stats.uploadRate == 0 && stats.downloadsState != null
      ? '—'
      : '↑${formats.megabytes(stats.uploadRate)}';
  return TableRow(
    children: [
      Padding(
        padding: const EdgeInsets.only(right: 6, bottom: 4),
        child: Monogram(profile),
      ),
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Text(profile.name, style: style),
      ),
      Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Text('↓${formats.megabytes(stats.downloadRate)}', style: muted),
      ),
      Text(up, style: muted),
    ],
  );
}

class _DesktopAttention extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final entries = ref.watch(attentionProvider);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SectionHeader(
          strings.sectionAttention,
          count: entries.length,
          urgent: entries.isNotEmpty,
          action: strings.seeAll,
          onAction: () => context.go('/attention'),
        ),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              strings.attentionEmpty,
              style: Theme.of(context).textTheme.bodyMedium!
                  .copyWith(color: colors.muted),
            ),
          ),
        for (final (index, entry) in entries.take(6).indexed) ...[
          if (index > 0) Divider(height: 1, color: colors.line),
          AttentionTile(key: ValueKey(entry.key), entry: entry, dense: true),
        ],
      ],
    );
  }
}

/// The line at the bottom of a desktop window with the servers' state, the
/// total speeds with their limits and when the data refreshed.
class DesktopStatusBar extends ConsumerWidget {
  /// Creates the bar.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final formats = Formats.of(context);
    final style = Theme.of(context).textTheme.bodySmall!
        .copyWith(color: colors.ink2);
    final totals = ref.watch(totalsProvider);
    final sessions = ref.watch(allSessionsProvider);
    final limited = sessions
        .where((s) => s.$2.stats.downloadLimit != null)
        .isNotEmpty;
    final turtles = [
      for (final (profile, session) in sessions)
        if (session.stats.alternativeSpeed ?? false) profile.name,
    ];
    final updated = sessions
        .map((s) => s.$2.updatedAt)
        .nonNulls
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    final now = ref.read(clockProvider)();
    final all = totals.connected == totals.servers;
    Widget part(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: child,
    );
    return Container(
      height: 30,
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      // A narrow window scrolls the facts out of view instead of breaking
      // the line.
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: .horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: Row(
                children: [
                  part(
                    Row(
                      spacing: 6,
                      children: [
                        Icon(
                          all
                              ? Symbols.check_circle_rounded
                              : Symbols.cloud_off_rounded,
                          size: 15,
                          fill: 1,
                          color: all ? colors.good : colors.bad,
                        ),
                        Text(
                          strings.serversConnected(
                            totals.connected,
                            totals.servers,
                          ),
                          style: style,
                        ),
                      ],
                    ),
                  ),
                  part(
                    Text(
                      '↓ ${formats.speed(totals.downloadRate)}'
                      '${limited ? '' : ' (${strings.noLimit})'}',
                      style: style,
                    ),
                  ),
                  part(
                    Text('↑ ${formats.speed(totals.uploadRate)}', style: style),
                  ),
                  if (turtles.isNotEmpty)
                    part(
                      Row(
                        spacing: 6,
                        children: [
                          TurtleIcon(size: 15, color: colors.ink2),
                          Text(
                            '${strings.turtleMode}: ${turtles.join(', ')}',
                            style: style,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (updated != null)
            part(
              Text(
                strings.refreshedAgo(formats.ago(updated, now)),
                style: style,
              ),
            ),
        ],
      ),
    );
  }
}
