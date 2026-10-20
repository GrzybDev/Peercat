import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/dashboard/speed_figure.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/sessions/speed_history.dart';
import 'package:peercat/features/stats/speed_chart.dart';
import 'package:peercat/l10n/app_localizations.dart';

typedef _Session = (ServerProfile, SessionState);

/// The speed chart at full size, with ranges, a crosshair, the limit line
/// and the share of each server.
class StatsPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  var _span = const Duration(minutes: 10);
  String? _scope;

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
                        children: [_Panel(child: chart)],
                      ),
                    ),
                    SizedBox(
                      width: 360,
                      child: Column(
                        crossAxisAlignment: .stretch,
                        spacing: Spacing.cardGap,
                        children: [
                          if (breakdown != null) _Panel(child: breakdown),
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
