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
  /// [opens] whether the link leads to another screen, shown by a chevron.
  const new(
    this.title, {
    this.count,
    this.urgent = false,
    this.action,
    this.onAction,
    this.subtitle,
    this.opens = true,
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

  /// Whether the link leads to another screen.
  final bool opens;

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
                  if (opens)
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

/// The capitalised overline above a group of settings or facts.
class Overline extends StatelessWidget {
  /// Creates the overline.
  ///
  /// [text] the group's name.
  /// [note] a lighter note after it.
  /// [trailing] a control at the end of the line.
  const new(this.text, {this.note, this.trailing, super.key});

  /// The group's name.
  final String text;

  /// A lighter note after it.
  final String? note;

  /// A control at the end of the line.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, Spacing.overlineGap, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text: text.toUpperCase(),
                style: theme.labelMedium!.copyWith(color: colors.muted),
                children: [
                  if (note case final note?)
                    TextSpan(
                      text: '  ·  $note',
                      style: theme.bodySmall!.copyWith(
                        color: colors.muted,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A rounded group of rows divided by lines, as in settings and lists on
/// the dashboard.
class GroupCard extends StatelessWidget {
  /// Creates the group.
  ///
  /// [children] the rows.
  /// [padding] the space around each row.
  const new({required this.children, this.padding, super.key});

  /// The rows.
  final List<Widget> children;

  /// The space around each row.
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    // A material, so list tiles inside draw their ink on the card.
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.group),
        side: BorderSide(color: colors.line),
      ),
      clipBehavior: .antiAlias,
      child: Column(
        children: [
          for (final (index, child) in children.indexed) ...[
            if (index > 0) Divider(height: 1, thickness: 1, color: colors.line),
            if (padding case final padding?)
              Padding(padding: padding, child: child)
            else
              child,
          ],
        ],
      ),
    );
  }
}

/// The number of an address in the order they are tried.
class NumberSquare extends StatelessWidget {
  /// Creates the square.
  ///
  /// [number] the number.
  /// [active] whether it is drawn in the accent.
  const new(this.number, {required this.active, super.key});

  /// The number.
  final int number;

  /// Whether it is drawn in the accent.
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: active ? colors.accent : colors.sunk,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$number',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: active ? colors.onAccent : colors.ink2,
        ),
      ),
    );
  }
}

/// A title with a muted line under it, as in app bars.
class BarTitle extends StatelessWidget {
  /// Creates the title.
  ///
  /// [title] the title.
  /// [subtitle] the line under it, if any.
  const new(this.title, {this.subtitle, super.key});

  /// The title.
  final String title;

  /// The line under it, if any.
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .start,
    children: [
      Text(title),
      if (subtitle case final subtitle?)
        Text(
          subtitle,
          style: Theme.of(context).textTheme.bodySmall!
              .copyWith(color: PeercatColors.of(context).muted),
        ),
    ],
  );
}

/// A note on a tinted background.
class TintedNote extends StatelessWidget {
  /// Creates the note.
  ///
  /// [text] the note.
  /// [accent] whether it is tinted by the accent rather than plain.
  const new(this.text, {this.accent = false, super.key});

  /// The note.
  final String text;

  /// Whether it is tinted by the accent rather than plain.
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final color = accent ? colors.accentText : colors.ink2;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: accent ? colors.accentSoft : colors.sunk,
        borderRadius: BorderRadius.circular(Radii.tile),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          spacing: 10,
          crossAxisAlignment: .start,
          children: [
            Icon(Symbols.info_rounded, size: 20, color: color),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall!
                    .copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A note under a group of settings.
class SettingsNote extends StatelessWidget {
  /// Creates the note.
  ///
  /// [text] the note.
  /// [color] the colour of the icon and the text, muted by default.
  const new(this.text, {this.color, super.key});

  /// The note.
  final String text;

  /// The colour of the icon and the text.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? PeercatColors.of(context).muted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
      child: Row(
        crossAxisAlignment: .start,
        spacing: 8,
        children: [
          Icon(Symbols.info_rounded, size: 16, color: color),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall!
                  .copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// The tone of a [StatusPill].
enum PillTone {
  /// Plain, as "connected": the green icon carries the meaning.
  neutral,

  /// Something works, as an address that answers.
  good,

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
  /// [shortLabel] the text when [label] does not fit.
  /// [icon] the icon before it.
  /// [iconColor] the icon's colour, the tone's by default.
  /// [tone] the pill's colours.
  const new(
    this.label, {
    this.shortLabel,
    this.icon,
    this.iconColor,
    this.tone = .neutral,
    super.key,
  });

  /// The text.
  final String label;

  /// The text when [label] does not fit.
  final String? shortLabel;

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
      .good => (colors.goodSoft, colors.goodText),
      .attention => (colors.attnSoft, colors.attnText),
      .error => (colors.badSoft, colors.badText),
      .accent => (colors.accentSoft, colors.accentText),
    };
    final style = Theme.of(context).textTheme.bodySmall!
        .copyWith(color: foreground, fontWeight: .w600);
    if (shortLabel case final short?) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final text = TextPainter(
            text: TextSpan(text: label, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final room = constraints.maxWidth - 18 - (icon == null ? 0 : 20);
          final fits = text.width <= room;
          text.dispose();
          return _pill(context, fits ? label : short, style, background);
        },
      );
    }
    return _pill(context, label, style, background);
  }

  Widget _pill(
    BuildContext context,
    String label,
    TextStyle style,
    Color background,
  ) {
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
            Icon(icon, size: 15, fill: 1, color: iconColor ?? style.color),
          Flexible(
            child: Text(label, maxLines: 1, overflow: .ellipsis, style: style),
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
