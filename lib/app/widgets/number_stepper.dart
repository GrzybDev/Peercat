import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';

/// A number changed in steps with − and + around it.
class NumberStepper extends StatelessWidget {
  /// Creates the stepper.
  ///
  /// [value] the number, or null when the selected items differ.
  /// [format] shows the number.
  /// [onChanged] called with the new number.
  /// [step] how much one press changes it.
  /// [min] the smallest number.
  /// [max] the largest number.
  /// [mixedLabel] shown when [value] is null.
  const new({
    required this.value,
    required this.format,
    required this.onChanged,
    this.step = 1,
    this.min = 0,
    this.max = 1 << 31,
    this.mixedLabel = '—',
    super.key,
  });

  /// The number, or null when the selected items differ.
  final num? value;

  /// Shows the number.
  final String Function(num value) format;

  /// Called with the new number.
  final ValueChanged<num> onChanged;

  /// How much one press changes it.
  final num step;

  /// The smallest number.
  final num min;

  /// The largest number.
  final num max;

  /// Shown when [value] is null.
  final String mixedLabel;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final value = this.value;
    Widget button(IconData icon, num? next) => IconButton(
      onPressed: next == null ? null : () => onChanged(next),
      icon: Icon(icon, size: 20),
      visualDensity: .compact,
    );
    return Container(
      height: 44,
      decoration: BoxDecoration(
        border: Border.all(color: colors.line2, width: 1.5),
        borderRadius: BorderRadius.circular(Radii.field),
      ),
      child: Row(
        mainAxisSize: .min,
        children: [
          button(
            Symbols.remove_rounded,
            value == null || value <= min
                ? null
                : value - step < min
                ? min
                : value - step,
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              border: Border.symmetric(
                vertical: BorderSide(color: colors.line),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              value == null ? mixedLabel : format(value),
              style: Theme.of(context).textTheme.bodyMedium!
                  .copyWith(fontWeight: .w700),
            ),
          ),
          button(
            Symbols.add_rounded,
            value == null
                ? min
                : value + step > max
                ? null
                : value + step,
          ),
        ],
      ),
    );
  }
}

/// A settings row with a title and a [NumberStepper] at its end.
class StepperRow extends StatelessWidget {
  /// Creates the row.
  ///
  /// [title] what the number is.
  /// [stepper] the stepper.
  /// [icon] the row's icon, or null for none.
  /// [subtitle] a line under the title, or null for none.
  const new({
    required this.title,
    required this.stepper,
    this.icon,
    this.subtitle,
    super.key,
  });

  /// What the number is.
  final String title;

  /// The stepper.
  final Widget stepper;

  /// The row's icon, or null for none.
  final IconData? icon;

  /// A line under the title, or null for none.
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final subtitle = this.subtitle;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 12, 8),
      child: Row(
        spacing: 12,
        children: [
          if (icon case final icon?) Icon(icon),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(title, style: text.titleSmall),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: text.bodySmall!.copyWith(
                      color: PeercatColors.of(context).muted,
                    ),
                  ),
              ],
            ),
          ),
          stepper,
        ],
      ),
    );
  }
}
