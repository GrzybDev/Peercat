import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';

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
