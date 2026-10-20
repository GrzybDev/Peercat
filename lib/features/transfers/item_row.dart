import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/live_values.dart';
import 'package:peercat/app/widgets/middle_ellipsis.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/state_glyph.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_presentation.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The fixed height of a row at a density, so long lists lay out only the
/// rows on screen.
///
/// [density] how much a row shows.
double rowExtent(Density density) => switch (density) {
  .compact => 46,
  .standard => 60,
  .detailed => 76,
};

/// One item of a list; it rebuilds only when its own item changes.
class ItemRow extends ConsumerWidget {
  /// Creates the row.
  ///
  /// [id] the item.
  /// [density] how much the row shows.
  /// [showServer] whether the server's monogram marks the row.
  const new(
    this.id, {
    this.density = .standard,
    this.showServer = true,
    super.key,
  });

  /// The item.
  final ItemId id;

  /// How much the row shows.
  final Density density;

  /// Whether the server's monogram marks the row.
  final bool showServer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(
      sessionProvider(id.serverId).select((s) => s.items[id.nativeId]),
    );
    if (item == null) return const SizedBox.shrink();
    final profile = ref.watch(
      profilesProvider.select(
        (profiles) => profiles.firstWhereOrNull((p) => p.id == id.serverId),
      ),
    );
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final strings = AppLocalizations.of(context);
    final formats = Formats.of(context);
    final now = ref.read(clockProvider)();
    final look = ItemPresentation.of(
      item,
      strings: strings,
      formats: formats,
      colors: colors,
      now: now,
    );
    final style = look.styleOf(colors);
    final queue = switch (item.extras) {
      TorrentExtras(:final queuePosition) => queuePosition + 1,
      _ => null,
    };
    final small = text.bodySmall!;
    final secondLine = Row(
      spacing: 5,
      children: [
        if (showServer && profile != null) Monogram(profile),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: look.label,
                  style: small.copyWith(
                    color: look.labelColor,
                    fontWeight: .w700,
                  ),
                ),
                if (look.details.isNotEmpty)
                  TextSpan(
                    text: '  ·  ${look.details}',
                    style: small.copyWith(color: colors.muted),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: .ellipsis,
          ),
        ),
      ],
    );
    final trailing = look.waitUntil != null
        ? CountdownChip(until: look.waitUntil!)
        : Column(
            mainAxisAlignment: .center,
            crossAxisAlignment: .end,
            spacing: 2,
            children: [
              if (look.value case final value?)
                Text(
                  value,
                  style: text.titleSmall!.copyWith(fontWeight: .w700),
                ),
              if (look.speed case final speed? when density != .compact)
                Text(speed, style: small.copyWith(color: colors.muted)),
            ],
          );
    return Container(
      height: rowExtent(density),
      padding: const EdgeInsets.symmetric(horizontal: Spacing.phoneMargin),
      child: Row(
        children: [
          StateGlyph(
            look.glyphState,
            size: density == .compact ? 28 : 36,
            queuePosition: queue,
            style: style,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: .center,
              crossAxisAlignment: .start,
              spacing: 3,
              children: [
                Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: MiddleEllipsisText(
                        item.name,
                        style: text.titleSmall,
                      ),
                    ),
                    if (density == .compact) trailing,
                  ],
                ),
                if (density != .compact)
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(child: secondLine),
                      if (look.speed != null && look.value == null)
                        Text(
                          look.speed!,
                          style: small.copyWith(color: colors.muted),
                        ),
                    ],
                  ),
                if (density == .detailed)
                  Text(
                    _thirdLine(item, strings, formats),
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: small.copyWith(color: colors.muted),
                  ),
                if (look.bar case final bar?)
                  ProgressLine(
                    value: bar,
                    color: style.bar,
                    striped: style.shape == .dottedCircle,
                  ),
              ],
            ),
          ),
          if (density != .compact &&
              (look.value != null || look.waitUntil != null)) ...[
            const SizedBox(width: 12),
            trailing,
          ],
        ],
      ),
    );
  }

  // The third line of the detailed density: fields that do not repeat the
  // second one.
  static String _thirdLine(
    DownloadItem item,
    AppLocalizations strings,
    Formats formats,
  ) => [
    if (item.uploadRate > 0) '↑${formats.speed(item.uploadRate)}',
    switch (item.extras) {
      TorrentExtras(:final peersSendingToUs, :final peersGettingFromUs) =>
        '$peersSendingToUs / $peersGettingFromUs',
      PackageExtras(:final hosts) => hosts.join(', '),
    },
    ...item.labels,
  ].join(' · ');
}

/// A countdown that ticks once a second until a moment, such as the end of a
/// file host's wait; it stops while Peercat is hidden.
class CountdownChip extends StatefulWidget {
  /// Creates the countdown.
  ///
  /// [until] the moment it counts to.
  const new({required this.until, super.key});

  /// The moment it counts to.
  final DateTime until;

  @override
  State<CountdownChip> createState() => _CountdownChipState();
}

class _CountdownChipState extends State<CountdownChip> {
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(CountdownChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedule();
  }

  // One wake-up per shown second, and none while hidden or after the end.
  void _schedule() {
    _timer?.cancel();
    final left = widget.until.difference(DateTime.now());
    if (!TickerMode.valuesOf(context).enabled || left.isNegative) return;
    _timer = Timer(Duration(milliseconds: left.inMilliseconds % 1000 + 1), () {
      if (!mounted) return;
      setState(_schedule);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final left = widget.until.difference(DateTime.now());
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.attnSoft,
        borderRadius: BorderRadius.circular(Radii.timer),
      ),
      child: Row(
        mainAxisSize: .min,
        spacing: 4,
        children: [
          Icon(Symbols.timer_rounded, size: 14, color: colors.attnText),
          Text(
            Formats.of(context).countdown(left),
            style: Theme.of(context).textTheme.bodySmall!
                .copyWith(color: colors.attnText, fontWeight: .w700),
          ),
        ],
      ),
    );
  }
}
