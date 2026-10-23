import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/live_values.dart';
import 'package:peercat/app/widgets/middle_ellipsis.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/state_glyph.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/sessions/ticking.dart';
import 'package:peercat/features/transfers/item_presentation.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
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
  /// [selected] whether the item is selected.
  /// [selecting] whether the list is in selection mode.
  /// [removalAt] when a pending removal from the list is sent, if one is.
  /// [onTap] called when the row is tapped.
  /// [onLongPress] called when the row is held.
  const new(
    this.id, {
    this.density = .standard,
    this.showServer = true,
    this.selected = false,
    this.selecting = false,
    this.removalAt,
    this.onTap,
    this.onLongPress,
    super.key,
  });

  /// The item.
  final ItemId id;

  /// How much the row shows.
  final Density density;

  /// Whether the server's monogram marks the row.
  final bool showServer;

  /// Whether the item is selected.
  final bool selected;

  /// Whether the list is in selection mode.
  final bool selecting;

  /// When a pending removal from the list is sent, if one is.
  final DateTime? removalAt;

  /// Called when the row is tapped.
  final VoidCallback? onTap;

  /// Called when the row is held.
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listed = ref.watch(
      sessionProvider(id.serverId).select((s) => s.items[id.nativeId]),
    );
    // A started package that left the list stays until its row folds away.
    final starting = ref.watch(startingProvider.select((s) => s[id]));
    final item = listed ?? starting?.item;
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
    final relative = ref.watch(settingsProvider.select((s) => s.relativeDates));
    final look = ItemPresentation.of(
      item,
      strings: strings,
      formats: formats,
      colors: colors,
      now: now,
      relativeDates: relative,
    );
    final style = look.styleOf(colors);
    final removing = removalAt != null;
    final moving = !removing && starting != null;
    final queue = switch (item.extras) {
      TorrentExtras(:final queuePosition) => queuePosition + 1,
      _ => null,
    };
    final nameStyle = text.titleSmall!.copyWith(
      decoration: removing ? TextDecoration.lineThrough : null,
      color: removing ? colors.muted : null,
    );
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
                  text: removing
                      ? strings.stateRemoving
                      : moving
                      ? strings.stateMoving
                      : look.label,
                  style: small.copyWith(
                    color: removing ? colors.ink2 : look.labelColor,
                    fontWeight: .w700,
                  ),
                ),
                if (removing)
                  WidgetSpan(
                    alignment: .baseline,
                    baseline: .alphabetic,
                    style: small,
                    child: Ticking.countdown(
                      until: removalAt!,
                      builder: (context, now) => Text(
                        '  ·  ${strings.inSeconds(_secondsLeft(now))}',
                        style: small.copyWith(color: colors.muted),
                        // The line scales the span's child with its text.
                        textScaler: .noScaling,
                      ),
                    ),
                  )
                else if (moving)
                  TextSpan(
                    text: '  ·  ${_movingLinks(item, strings)}',
                    style: small.copyWith(color: colors.muted),
                  )
                else ...[
                  if (look.lead.isNotEmpty)
                    TextSpan(
                      text: '  ·  ${look.lead}',
                      style: small.copyWith(color: colors.muted),
                    ),
                  if (look.alert case final alert?)
                    TextSpan(
                      text: '  ·  $alert',
                      style: small.copyWith(
                        color: colors.badText,
                        fontWeight: .w600,
                      ),
                    ),
                  if (look.checking) ...[
                    TextSpan(
                      text: '  ·  ',
                      style: small.copyWith(color: colors.muted),
                    ),
                    WidgetSpan(
                      alignment: .middle,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(end: 4),
                        child: SizedBox.square(
                          dimension: 10,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: colors.accentText,
                          ),
                        ),
                      ),
                    ),
                    TextSpan(
                      text: strings.linksChecking,
                      style: small.copyWith(color: colors.muted),
                    ),
                  ] else if (look.details.isNotEmpty)
                    TextSpan(
                      text: '  ·  ${look.details}',
                      style: small.copyWith(color: colors.muted),
                    ),
                ],
              ],
            ),
            maxLines: 1,
            overflow: .ellipsis,
          ),
        ),
      ],
    );
    final trailing = removing
        ? _RemovalRing(at: removalAt!)
        : look.waitUntil != null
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
    final row = AnimatedContainer(
      duration: motion(context, Motion.toggle),
      height: rowExtent(density),
      color: selected ? colors.accentSoft : colors.surface.withValues(alpha: 0),
      padding: const EdgeInsets.symmetric(horizontal: Spacing.phoneMargin),
      child: Row(
        children: [
          MotionSize(
            duration: Motion.toggle,
            child: selecting
                ? Padding(
                    padding: const EdgeInsetsDirectional.only(end: 12),
                    child: _SelectionMark(selected: selected),
                  )
                : const SizedBox.shrink(),
          ),
          AnimatedOpacity(
            opacity: removing ? 0.4 : 1,
            duration: motion(context, Motion.toggle),
            child: StateGlyph(
              look.glyphState,
              size: density == .compact ? 28 : 36,
              queuePosition: queue,
              style: style,
              // The text beside the glyph names the state, except in a
              // compact row.
              label: density == .compact
                  ? moving
                        ? strings.stateMoving
                        : look.glyphLabel ?? look.label
                  : look.glyphLabel,
              busy: moving,
            ),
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
                      child: MiddleEllipsisText(item.name, style: nameStyle),
                    ),
                    if (density == .compact) trailing,
                  ],
                ),
                if (density != .compact)
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(child: secondLine),
                      if (!removing && look.speed != null && look.value == null)
                        Text(
                          look.speed!,
                          style: small.copyWith(color: colors.muted),
                        ),
                    ],
                  ),
                if (density == .detailed)
                  Text(
                    _thirdLine(item, strings, formats, now, relative),
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: small.copyWith(color: colors.muted),
                  ),
                if (look.bar case final bar? when !removing)
                  ProgressLine(
                    value: bar,
                    color: style.bar,
                    striped: style.shape == .dottedCircle,
                  ),
              ],
            ),
          ),
          if (density != .compact &&
              (look.value != null || removing || look.waitUntil != null)) ...[
            const SizedBox(width: 12),
            trailing,
          ],
        ],
      ),
    );
    return Semantics(
      selected: selected,
      child: InkWell(
        onTap: listed == null ? null : onTap,
        onLongPress: listed == null ? null : onLongPress,
        child: row,
      ),
    );
  }

  // The links a start moves: all but those whose file is gone.
  static String _movingLinks(DownloadItem item, AppLocalizations strings) {
    final links = switch (item.extras) {
      PackageExtras(:final links) => links,
      TorrentExtras() => const <HosterLink>[],
    };
    return strings.linksMoving(
      links.where((link) => link.availability != .offline).length,
      links.length,
    );
  }

  int _secondsLeft(DateTime now) =>
      (removalAt!.difference(now).inMilliseconds / 1000).ceil().clamp(0, 99);

  // The third line of the detailed density: fields that do not repeat the
  // second one; for a package waiting for a start, how far its check is or
  // when it was added.
  static String _thirdLine(
    DownloadItem item,
    AppLocalizations strings,
    Formats formats,
    DateTime now,
    bool relative,
  ) => [
    if (item.uploadRate > 0) '↑${formats.speed(item.uploadRate)}',
    switch (item.extras) {
      TorrentExtras(:final peersSendingToUs, :final peersGettingFromUs) =>
        '$peersSendingToUs / $peersGettingFromUs',
      PackageExtras(:final hosts) => hosts.join(', '),
    },
    if (item.extras case PackageExtras(:final links, checking: true))
      strings.linksCheckedInline(
        links.where((link) => link.availability != .unknown).length,
        links.length,
      )
    else if (item.addedAt case final added? when item.state == .collected)
      strings.addedMoment(formats.moment(added, now, relative: relative)),
    ...item.labels,
  ].join(' · ');
}

class _SelectionMark extends StatelessWidget {
  const new({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return AnimatedContainer(
      duration: motion(context, Motion.toggle),
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? colors.accent : colors.surface.withValues(alpha: 0),
        border: Border.all(
          color: selected ? colors.accent : colors.line2,
          width: 2,
        ),
      ),
      child: selected
          ? Icon(
              Symbols.check_rounded,
              size: 18,
              color: colors.onAccent,
              weight: 700,
            )
          : null,
    );
  }
}

/// A countdown that ticks once a second until a moment, such as the end of a
/// file host's wait; it stops while Peercat is hidden.
class CountdownChip extends StatelessWidget {
  /// Creates the countdown.
  ///
  /// [until] the moment it counts to.
  const new({required this.until, super.key});

  /// The moment it counts to.
  final DateTime until;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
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
          Ticking.countdown(
            until: until,
            builder: (context, now) => Text(
              Formats.of(context).countdown(until.difference(now)),
              style: Theme.of(context).textTheme.bodySmall!
                  .copyWith(color: colors.attnText, fontWeight: .w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// The ring that empties over the seconds before a removal is sent.
class _RemovalRing extends ConsumerStatefulWidget {
  const new({required this.at});

  final DateTime at;

  @override
  ConsumerState<_RemovalRing> createState() => _RemovalRingState();
}

class _RemovalRingState extends ConsumerState<_RemovalRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.removalCountdown,
  );

  @override
  void initState() {
    super.initState();
    final left = widget.at.difference(ref.read(clockProvider)());
    final total = Motion.removalCountdown.inMilliseconds;
    _controller.value = 1 - (left.inMilliseconds / total).clamp(0, 1);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final seconds =
            (Motion.removalCountdown.inSeconds * (1 - _controller.value))
                .ceil();
        return Row(
          mainAxisSize: .min,
          spacing: 6,
          children: [
            SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(
                value: 1 - _controller.value,
                strokeWidth: 3,
                color: colors.accent,
                backgroundColor: colors.sunk,
              ),
            ),
            Text(
              AppLocalizations.of(context).durationSeconds(seconds),
              style: Theme.of(context).textTheme.bodySmall!
                  .copyWith(color: colors.muted),
            ),
          ],
        );
      },
    );
  }
}
