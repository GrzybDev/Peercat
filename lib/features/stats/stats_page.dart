import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/ads.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/app/widgets/turtle_icon.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/dashboard/speed_figure.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/sessions/speed_history.dart';
import 'package:peercat/features/stats/limits_sheet.dart';
import 'package:peercat/features/stats/speed_chart.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat_ads/peercat_ads.dart';

typedef _Session = (ServerProfile, SessionState);

/// The speed chart at full size, with ranges, a crosshair, the limit line,
/// the share of each server and the slow mode.
class StatsPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  var _span = const Duration(minutes: 10);
  String? _scope;
  String? _totalsOf;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final all = ref.watch(allSessionsProvider);
    final scoped = [
      for (final entry in all)
        if (_scope == null || entry.$1.id == _scope) entry,
    ];
    final wide = AppLayout.of(context) != .phone;
    final chart = _ChartPanel(
      sessions: scoped,
      span: _span,
      onSpan: (span) => setState(() => _span = span),
      height: wide ? 300 : 200,
    );
    final breakdown = scoped.length > 1 ? _Breakdown(sessions: scoped) : null;
    final cards = [const _SlowModeCard(), _ServerStatsLink(serverId: _scope)];
    final ads = ref.watch(adsAllowedProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.navStats),
        actions: [
          if (all.length > 1)
            _ScopeButton(
              scope: _scope,
              onScope: (scope) => setState(() => _scope = scope),
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: wide
          ? ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
              children: [
                Row(
                  crossAxisAlignment: .start,
                  spacing: Spacing.cardGap,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .stretch,
                        spacing: Spacing.cardGap,
                        children: [
                          _Panel(child: chart),
                          _Panel(
                            child: _ServerStatsBody(
                              serverId: _totalsOf,
                              onServer: (id) => setState(() => _totalsOf = id),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 360,
                      child: Column(
                        crossAxisAlignment: .stretch,
                        spacing: Spacing.cardGap,
                        children: [
                          if (breakdown != null) _Panel(child: breakdown),
                          const _SlowModeCard(),
                          if (ads) const AdSlot(placement: .stats),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                chart,
                if (breakdown != null) ...[
                  Overline(strings.byServer),
                  _Panel(child: breakdown),
                ],
                for (final card in cards) ...[
                  const SizedBox(height: Spacing.cardGap),
                  card,
                ],
                if (ads) const AdSlot(placement: .stats),
              ],
            ),
    );
  }
}

class _Panel extends StatelessWidget {
  const new({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(Radii.group),
        border: Border.all(color: colors.line),
      ),
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    );
  }
}

class _ScopeButton extends ConsumerWidget {
  const new({required this.scope, required this.onScope});

  final String? scope;
  final ValueChanged<String?> onScope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final profiles = [
      for (final (profile, _) in ref.watch(allSessionsProvider)) profile,
    ];
    final chosen = profiles.where((p) => p.id == scope).firstOrNull;
    return PopupMenuButton<String>(
      initialValue: scope ?? '',
      onSelected: (id) => onScope(id.isEmpty ? null : id),
      itemBuilder: (context) => [
        PopupMenuItem(value: '', child: Text(strings.allServers)),
        for (final profile in profiles)
          PopupMenuItem(
            value: profile.id,
            child: Row(
              spacing: 8,
              children: [Monogram(profile), Text(profile.name)],
            ),
          ),
      ],
      child: IgnorePointer(
        child: OutlinedButton.icon(
          onPressed: () {},
          icon: chosen == null
              ? const Icon(Symbols.dns_rounded)
              : Monogram(chosen),
          label: Text(chosen?.name ?? strings.allServers),
        ),
      ),
    );
  }
}

class _ChartPanel extends ConsumerWidget {
  const new({
    required this.sessions,
    required this.span,
    required this.onSpan,
    required this.height,
  });

  final List<_Session> sessions;
  final Duration span;
  final ValueChanged<Duration> onSpan;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final histories = [
      for (final (profile, _) in sessions)
        ref.watch(speedHistoryProvider(profile.id)),
    ];
    final down = sessions.fold(0, (sum, s) => sum + s.$2.stats.downloadRate);
    final up = sessions.fold(0, (sum, s) => sum + s.$2.stats.uploadRate);
    final now = ref.watch(clockProvider)();
    final peak = SpeedHistory.total(
      histories,
      now.subtract(span),
      now,
      points: 120,
    ).fold(0, (top, sample) => max(top, sample.down));
    // Only torrent servers upload; a sum is drawn when all of them limit it.
    final uploaders = [
      for (final (_, session) in sessions)
        if (session.stats.downloadsState == null) session.stats.uploadLimit,
    ];
    final uploadLimit = uploaders.isNotEmpty && !uploaders.contains(null)
        ? uploaders.fold(0, (sum, limit) => sum + limit!)
        : null;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SegmentedButton<Duration>(
          showSelectedIcon: false,
          segments: [
            for (final value in const [
              Duration(minutes: 2),
              Duration(minutes: 10),
              Duration(hours: 1),
              Duration(hours: 24),
            ])
              ButtonSegment(
                value: value,
                label: Text(spanLabel(strings, value)),
              ),
          ],
          selected: {span},
          onSelectionChanged: (value) => onSpan(value.single),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 18,
          crossAxisAlignment: .end,
          children: [
            SpeedFigure(
              rate: down,
              direction: .down,
              style: text.displayLarge!,
            ),
            SpeedFigure(
              rate: up,
              direction: .up,
              style: text.displayMedium!.copyWith(fontSize: 34),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: height,
          child: SpeedChart(
            histories: histories,
            span: span,
            uploadLimit: uploadLimit,
            scrub: true,
          ),
        ),
        const SizedBox(height: 8),
        DefaultTextStyle(
          style: text.bodySmall!.copyWith(color: colors.muted),
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: .spaceBetween,
            children: [
              Wrap(
                spacing: 12,
                children: [
                  _Key(color: colors.down, label: strings.legendDownload),
                  _Key(color: colors.up, label: strings.legendUpload),
                  if (uploadLimit != null)
                    _Key(
                      color: colors.up,
                      label: strings.legendLimit,
                      dashed: true,
                    ),
                ],
              ),
              Text.rich(
                TextSpan(
                  text: '${strings.peak} ',
                  children: [
                    TextSpan(
                      text: formats.speed(peak),
                      style: TextStyle(color: colors.ink, fontWeight: .w700),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const new({required this.color, required this.label, this.dashed = false});

  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: .min,
    spacing: 5,
    children: [
      Row(
        spacing: 2,
        children: [
          for (var i = 0; i < (dashed ? 2 : 1); i++)
            Container(
              width: dashed ? 5 : 12,
              height: 3,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
      Text(label),
    ],
  );
}

/// The total speeds split into the servers' shares, in their colours.
class _Breakdown extends StatelessWidget {
  const new({required this.sessions});

  final List<_Session> sessions;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 14,
      children: [
        _ShareBar(
          title: strings.directionDownload,
          parts: [
            for (final (profile, session) in sessions)
              (profile, session.stats.downloadRate),
          ],
        ),
        _ShareBar(
          title: strings.directionUpload,
          parts: [
            for (final (profile, session) in sessions)
              if (session.stats.downloadsState == null)
                (profile, session.stats.uploadRate),
          ],
        ),
      ],
    );
  }
}

class _ShareBar extends StatelessWidget {
  const new({required this.title, required this.parts});

  final String title;
  final List<(ServerProfile, int)> parts;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final total = parts.fold(0, (sum, part) => sum + part.$2);
    final shown = [
      for (final part in parts)
        if (part.$2 > 0) part,
    ];
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 6,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: text.titleSmall)),
            Text(
              formats.speed(total),
              style: text.bodySmall!.copyWith(color: colors.ink2),
            ),
          ],
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(Radii.progress),
          child: SizedBox(
            height: 10,
            child: shown.isEmpty
                ? ColoredBox(color: colors.sunk)
                : Row(
                    spacing: 2,
                    children: [
                      for (final (profile, rate) in shown)
                        Expanded(
                          flex: max(1, rate * 1000 ~/ max(total, 1)),
                          child: AnimatedContainer(
                            duration: motion(context, Motion.progress),
                            color: serverColorOf(profile.color, colors),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (final (profile, rate) in shown)
              Row(
                mainAxisSize: .min,
                spacing: 5,
                children: [
                  Monogram(profile, size: 14),
                  Text(
                    '${profile.name} ${formats.megabytes(rate)}',
                    style: text.bodySmall!.copyWith(color: colors.ink2),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _SlowModeCard extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final (on, of) = ref.watch(slowModeProvider);
    if (of == 0) return const SizedBox.shrink();
    return GroupCard(
      children: [
        ListTile(
          leading: TurtleIcon(color: on > 0 ? colors.accent : null),
          title: Text(strings.turtleMode),
          subtitle: Text(
            on == 0
                ? strings.slowModeOff
                : of == 1
                ? strings.slowModeOn
                : strings.slowModeOnFor(on, of),
          ),
          trailing: FilledButton.tonal(
            onPressed: () => unawaited(showLimitsSheet(context)),
            child: Text(strings.limits),
          ),
        ),
      ],
    );
  }
}

class _ServerStatsLink extends StatelessWidget {
  const new({required this.serverId});

  final String? serverId;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return GroupCard(
      children: [
        ListTile(
          leading: const Icon(Symbols.query_stats_rounded),
          title: Text(strings.serverStats),
          subtitle: Text(strings.serverStatsHint),
          trailing: const Icon(Symbols.chevron_right_rounded),
          onTap: () => unawaited(
            context.push(
              serverId == null ? '/stats/servers' : '/stats/servers/$serverId',
            ),
          ),
        ),
      ],
    );
  }
}

/// What a server moved in this run and in all, and per hour over the last
/// day as far as Peercat saw it.
class ServerStatsPage extends ConsumerStatefulWidget {
  /// Creates the page.
  ///
  /// [serverId] the server shown first, or null for the first one.
  const new({this.serverId, super.key});

  /// The server shown first, or null for the first one.
  final String? serverId;

  @override
  ConsumerState<ServerStatsPage> createState() => _ServerStatsPageState();
}

class _ServerStatsPageState extends ConsumerState<ServerStatsPage> {
  late String? _serverId = widget.serverId;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final sessions = ref.watch(allSessionsProvider);
    final current =
        sessions.where((s) => s.$1.id == _serverId).firstOrNull ??
        sessions.firstOrNull;
    final info = current?.$2.info;
    return Scaffold(
      appBar: AppBar(
        title: _Title(
          title: strings.serverStats,
          subtitle: info == null
              ? null
              : '${current!.$1.name} · ${info.version}',
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: [
              _ServerStatsBody(
                serverId: _serverId,
                onServer: (id) => setState(() => _serverId = id),
              ),
              if (ref.watch(adsAllowedProvider))
                const AdSlot(placement: .serverStats),
            ],
          ),
        ),
      ),
    );
  }
}

/// One server's totals and hourly downloads, with chips to pick the server.
class _ServerStatsBody extends ConsumerWidget {
  const new({required this.serverId, required this.onServer});

  final String? serverId;
  final ValueChanged<String> onServer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final sessions = ref.watch(allSessionsProvider);
    final current =
        sessions.where((s) => s.$1.id == serverId).firstOrNull ??
        sessions.firstOrNull;
    if (current == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        if (sessions.length > 1)
          SingleChildScrollView(
            scrollDirection: .horizontal,
            child: Row(
              spacing: 8,
              children: [
                for (final (profile, _) in sessions)
                  ChoiceChip(
                    avatar: Monogram(profile),
                    label: Text(profile.name),
                    selected: profile.id == current.$1.id,
                    onSelected: (_) => onServer(profile.id),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: motion(context, Motion.toggle * 2),
          child: _ServerTotals(
            key: ValueKey(current.$1.id),
            stats: current.$2.stats,
          ),
        ),
        Overline(strings.downloadedPerHour, note: strings.lastDay),
        _HourlyBars(serverId: current.$1.id),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const new({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final subtitle = this.subtitle;
    return Column(
      crossAxisAlignment: .start,
      children: [
        Text(title),
        if (subtitle != null)
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall!
                .copyWith(color: colors.muted),
          ),
      ],
    );
  }
}

class _ServerTotals extends StatelessWidget {
  const new({required this.stats, super.key});

  final ServerStats stats;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final (session, all) = (stats.sessionTotals, stats.allTimeTotals);
    if (session == null || all == null) {
      return GroupCard(
        children: [
          ListTile(
            leading: const Icon(Symbols.info_rounded),
            title: Text(strings.noTotals),
          ),
        ],
      );
    }
    String ratio(TransferTotals totals) =>
        totals.ratio == null ? '—' : formats.ratio(totals.ratio!);
    final rows = [
      (
        strings.rowDownloaded,
        formats.bytes(session.downloadedBytes),
        formats.bytes(all.downloadedBytes),
      ),
      (
        strings.rowUploaded,
        formats.bytes(session.uploadedBytes),
        formats.bytes(all.uploadedBytes),
      ),
      (strings.rowRatio, ratio(session), ratio(all)),
      (
        strings.rowFilesAdded,
        formats.count(session.filesAdded),
        formats.count(all.filesAdded),
      ),
      (
        strings.rowActive,
        formats.duration(session.active),
        formats.duration(all.active),
      ),
      (strings.rowStarts, '—', formats.count(all.starts)),
    ];
    Widget figure(String label, String value) => Expanded(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(Radii.tile),
          border: Border.all(color: colors.line),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              Text(label, style: text.bodySmall!.copyWith(color: colors.ink2)),
              Text(value, style: text.headlineMedium),
            ],
          ),
        ),
      ),
    );
    final cell = text.bodyMedium!.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
      fontWeight: .w600,
    );
    final head = text.bodySmall!.copyWith(color: colors.muted);
    return Column(
      crossAxisAlignment: .stretch,
      spacing: Spacing.cardGap,
      children: [
        Row(
          spacing: Spacing.cardGap,
          children: [
            figure(strings.ratioInAll, ratio(all)),
            figure(strings.uploadedInAll, formats.bytes(all.uploadedBytes)),
          ],
        ),
        GroupCard(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: Table(
                columnWidths: const {
                  0: FlexColumnWidth(),
                  1: IntrinsicColumnWidth(),
                  2: IntrinsicColumnWidth(),
                },
                defaultVerticalAlignment: .middle,
                children: [
                  TableRow(
                    children: [
                      const SizedBox.shrink(),
                      _cell(Text(strings.thisRun, style: head)),
                      _cell(Text(strings.inAll, style: head)),
                    ],
                  ),
                  for (final (label, now, ever) in rows)
                    TableRow(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          child: Text(
                            label,
                            style: text.bodyMedium!.copyWith(
                              color: colors.ink2,
                            ),
                          ),
                        ),
                        _cell(Text(now, style: cell)),
                        _cell(Text(ever, style: cell)),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  static Widget _cell(Widget child) => Padding(
    padding: const EdgeInsets.only(left: 24),
    child: Align(alignment: AlignmentDirectional.centerEnd, child: child),
  );
}

class _HourlyBars extends ConsumerWidget {
  const new({required this.serverId});

  final String serverId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final history = ref.watch(speedHistoryProvider(serverId));
    final now = ref.watch(clockProvider)();
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) {
        final hours = history.downloadedPerHour(now);
        final top = hours.fold(0, (most, bytes) => max(most, bytes ?? 0));
        final first = now.subtract(const Duration(hours: 23));
        final middle = now.subtract(const Duration(hours: 12));
        return Column(
          crossAxisAlignment: .stretch,
          spacing: 6,
          children: [
            SizedBox(
              height: 72,
              child: Row(
                crossAxisAlignment: .end,
                spacing: 3,
                children: [
                  for (final bytes in hours)
                    Expanded(
                      child: Tooltip(
                        message: bytes == null
                            ? strings.noHistory
                            : formats.bytes(bytes),
                        child: bytes == null
                            ? Container(
                                height: 3,
                                decoration: BoxDecoration(
                                  color: colors.line,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              )
                            : AnimatedContainer(
                                duration: motion(context, Motion.progress),
                                height: max(3, 72 * bytes / max(top, 1)),
                                decoration: BoxDecoration(
                                  color: colors.down,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(3),
                                  ),
                                ),
                              ),
                      ),
                    ),
                ],
              ),
            ),
            DefaultTextStyle(
              style: text.bodySmall!.copyWith(
                color: colors.muted,
                fontSize: 11,
              ),
              child: Row(
                mainAxisAlignment: .spaceBetween,
                children: [
                  Text(_hour(formats, first, now, strings)),
                  Text(_hour(formats, middle, now, strings)),
                  Text(strings.chartNow),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  static String _hour(
    Formats formats,
    DateTime at,
    DateTime now,
    AppLocalizations strings,
  ) {
    final hour = DateTime(at.year, at.month, at.day, at.toLocal().hour);
    final time = formats.time(hour);
    return at.toLocal().day == now.toLocal().day
        ? time
        : strings.timeYesterday(time);
  }
}
