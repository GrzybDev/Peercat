import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';

/// The heading of a dashboard or list section with an optional count and a
/// link to the full view.
class SectionHeader extends StatelessWidget {
  /// Creates the heading.
  ///
  /// [title] the section's name.
  /// [count] the number of items, shown in a badge.
  /// [urgent] whether the count is drawn in the attention colour.
  /// [action] the link's label.
  /// [onAction] called when the link is tapped.
  /// [subtitle] a line under the name.
  const new(
    this.title, {
    this.count,
    this.urgent = false,
    this.action,
    this.onAction,
    this.subtitle,
    super.key,
  });

  /// The section's name.
  final String title;

  /// The number of items.
  final int? count;

  /// Whether the count is drawn in the attention colour.
  final bool urgent;

  /// The link's label.
  final String? action;

  /// Called when the link is tapped.
  final VoidCallback? onAction;

  /// A line under the name.
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Flexible(child: Text(title, style: text.titleMedium)),
                    if (count case final count?)
                      CountBadge(count: count, urgent: urgent),
                  ],
                ),
                if (subtitle case final subtitle?)
                  Text(
                    subtitle,
                    style: text.bodySmall!.copyWith(color: colors.muted),
                  ),
              ],
            ),
          ),
          if (action case final action?)
            TextButton(
              onPressed: onAction,
              child: Row(
                mainAxisSize: .min,
                spacing: 2,
                children: [
                  Text(action),
                  const Icon(Symbols.chevron_right_rounded, size: 18),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A count in a round badge whose number slides when it changes.
class CountBadge extends StatelessWidget {
  /// Creates the badge.
  ///
  /// [count] the number.
  /// [urgent] whether it is drawn in the attention colour.
  const new({required this.count, this.urgent = false, super.key});

  /// The number.
  final int count;

  /// Whether it is drawn in the attention colour.
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return AnimatedContainer(
      duration: motion(context, Motion.toggle),
      constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: urgent ? colors.attnFill : colors.sunk,
        borderRadius: BorderRadius.circular(11),
      ),
      child: SlidingCount(
        count: count,
        style: text.labelSmall!.copyWith(
          fontWeight: const FontWeight(750),
          color: urgent ? colors.onAttn : colors.ink2,
        ),
      ),
    );
  }
}

/// A number that slides up when it grows and down when it shrinks.
class SlidingCount extends StatelessWidget {
  /// Creates the number.
  ///
  /// [count] the number.
  /// [style] the text's style.
  const new({required this.count, this.style, super.key});

  /// The number.
  final int count;

  /// The text's style.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: motion(context, Motion.toggle * 1.5),
    transitionBuilder: (child, animation) {
      final incoming = child.key == ValueKey(count);
      return ClipRect(
        child: SlideTransition(
          position: Tween(
            begin: Offset(0, incoming ? 0.6 : -0.6),
            end: Offset.zero,
          ).animate(animation),
          child: FadeTransition(opacity: animation, child: child),
        ),
      );
    },
    child: Text('$count', key: ValueKey(count), style: style),
  );
}

/// The tone of a [StatusPill].
enum PillTone {
  /// Plain, as "connected": the green icon carries the meaning.
  neutral,

  /// Something waits.
  attention,

  /// Something failed.
  error,

  /// Chosen or highlighted.
  accent,
}

/// A small rounded label with an icon, such as "3 of 3 connected".
class StatusPill extends StatelessWidget {
  /// Creates the pill.
  ///
  /// [label] the text.
  /// [icon] the icon before it.
  /// [iconColor] the icon's colour, the tone's by default.
  /// [tone] the pill's colours.
  const new(
    this.label, {
    this.icon,
    this.iconColor,
    this.tone = .neutral,
    super.key,
  });

  /// The text.
  final String label;

  /// The icon before it.
  final IconData? icon;

  /// The icon's colour.
  final Color? iconColor;

  /// The pill's colours.
  final PillTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final (background, foreground) = switch (tone) {
      .neutral => (colors.sunk, colors.ink2),
      .attention => (colors.attnSoft, colors.attnText),
      .error => (colors.badSoft, colors.badText),
      .accent => (colors.accentSoft, colors.accentText),
    };
    return AnimatedContainer(
      duration: motion(context, Motion.toggle),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: .min,
        spacing: 5,
        children: [
          if (icon case final icon?)
            Icon(icon, size: 15, fill: 1, color: iconColor ?? foreground),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: .ellipsis,
              style: Theme.of(context).textTheme.bodySmall!
                  .copyWith(color: foreground, fontWeight: .w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// A keyboard shortcut drawn as a key, shown on desktop buttons and menus.
class KeyCap extends StatelessWidget {
  /// Creates the key.
  ///
  /// [keys] the shortcut, such as "Ctrl+F".
  /// [inverse] whether it sits on a filled accent button.
  const new(this.keys, {this.inverse = false, super.key});

  /// The shortcut.
  final String keys;

  /// Whether it sits on a filled accent button.
  final bool inverse;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: inverse ? colors.onAccent.withValues(alpha: 0.9) : colors.raise,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: inverse ? Colors.transparent : colors.line2),
      ),
      child: Text(
        keys,
        style: TextStyle(
          fontFamily: 'IBM Plex Mono',
          fontSize: 11,
          height: 1.3,
          color: inverse ? colors.accentText : colors.muted,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
