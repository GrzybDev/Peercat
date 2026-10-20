import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';

/// One option of [ChoiceTiles].
final class const Choice<T>({
  /// The value the option stands for.
  required final T value,

  /// The option's name.
  required final String title,

  /// The icon above the name.
  final IconData? icon,

  /// A short description under the name.
  final String? subtitle,
}) {
  /// Creates the option.
  this;
}

/// A small set of options as centred tiles: icon on top, name and a short
/// description; the chosen tile is marked by the accent alone.
class ChoiceTiles<T> extends StatelessWidget {
  /// Creates the tiles.
  ///
  /// [choices] the options.
  /// [selected] the chosen value, if any.
  /// [onSelected] called with the value of a tapped tile.
  /// [perRow] how many tiles share a row.
  const new({
    required this.choices,
    required this.selected,
    required this.onSelected,
    this.perRow,
    super.key,
  });

  /// The options.
  final List<Choice<T>> choices;

  /// The chosen value, if any.
  final T? selected;

  /// Called with the value of a tapped tile.
  final ValueChanged<T> onSelected;

  /// How many tiles share a row; all by default.
  final int? perRow;

  @override
  Widget build(BuildContext context) {
    final perRow = this.perRow ?? choices.length;
    final rows = [
      for (var start = 0; start < choices.length; start += perRow)
        choices.sublist(start, (start + perRow).clamp(0, choices.length)),
    ];
    return Column(
      spacing: 8,
      children: [
        for (final row in rows)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: .stretch,
              spacing: 8,
              children: [
                for (final choice in row)
                  Expanded(
                    child: _Tile(
                      choice: choice,
                      selected: choice.value == selected,
                      onTap: () => onSelected(choice.value),
                    ),
                  ),
                for (var gap = row.length; gap < perRow; gap++) const Spacer(),
              ],
            ),
          ),
      ],
    );
  }
}

class _Tile<T> extends StatelessWidget {
  const new({
    required this.choice,
    required this.selected,
    required this.onTap,
  });

  final Choice<T> choice;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final foreground = selected ? colors.accentText : colors.ink;
    final tile = AnimatedContainer(
      duration: motion(context, Motion.toggle),
      curve: Easing.standard,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: selected ? colors.accentSoft : colors.surface,
        borderRadius: BorderRadius.circular(Radii.tile),
        border: Border.all(
          color: selected ? colors.accent : colors.line2,
          width: 1.5,
        ),
      ),
      child: Column(
        mainAxisAlignment: .center,
        spacing: 4,
        children: [
          if (choice.icon case final icon?)
            Icon(
              icon,
              size: 24,
              color: selected ? colors.accent : colors.ink2,
              fill: selected ? 1 : 0,
            ),
          _Unbroken(
            choice.title,
            style: text.bodyMedium!.copyWith(
              fontWeight: .w700,
              color: foreground,
              height: 1.2,
            ),
          ),
          if (choice.subtitle case final subtitle?)
            _Unbroken(
              subtitle,
              style: text.bodySmall!.copyWith(
                fontSize: 12,
                color: selected ? colors.accentText : colors.muted,
              ),
            ),
        ],
      ),
    );
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.tile),
          onTap: onTap,
          child: tile,
        ),
      ),
    );
  }
}

// A centred text that wraps between its words; a single word shrinks to
// the tile's width rather than breaking in the middle.
class _Unbroken extends StatelessWidget {
  const new(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => text.contains(' ')
      ? Text(text, textAlign: .center, style: style)
      : FittedBox(
          fit: .scaleDown,
          child: Text(text, maxLines: 1, softWrap: false, style: style),
        );
}
