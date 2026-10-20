import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/live_values.dart';

/// The padding of a details tab's scrolling content.
const detailsTabPadding = EdgeInsets.fromLTRB(16, 14, 16, 32);

/// One fact of the details: a name, a value and an optional grey note.
final class const Fact({
  /// The fact's name.
  required final String label,

  /// The value.
  required final String value,

  /// A grey note after the value, such as an average.
  final String? note,

  /// Whether the value is set in the monospaced face, as hashes and paths.
  final bool mono = false,

  /// Whether the fact takes the whole width.
  final bool wide = false,

  /// A link at the end, such as "Move".
  final String? action,

  /// Called when the link is tapped.
  final VoidCallback? onAction,

  /// A widget in place of the value, such as labels.
  final Widget? child,
}) {
  /// Creates the fact.
  this;
}

/// Facts in two columns in a rounded group; holding a fact copies its
/// value.
class FactGrid extends StatelessWidget {
  /// Creates the grid.
  ///
  /// [facts] the facts in reading order.
  const new(this.facts, {super.key});

  /// The facts in reading order.
  final List<Fact> facts;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final rows = <List<Fact>>[];
    for (final fact in facts) {
      if (fact.wide ||
          rows.isEmpty ||
          rows.last.length == 2 ||
          rows.last.first.wide) {
        rows.add([fact]);
      } else {
        rows.last.add(fact);
      }
    }
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.group),
        side: BorderSide(color: colors.line),
      ),
      clipBehavior: .antiAlias,
      child: Column(
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) Divider(height: 1, thickness: 1, color: colors.line),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: .stretch,
                children: [
                  for (final (column, fact) in row.indexed) ...[
                    if (column > 0)
                      VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: colors.line,
                      ),
                    Expanded(child: _FactCell(fact)),
                  ],
                  if (row.length == 1 && !row.single.wide) ...[
                    VerticalDivider(width: 1, thickness: 1, color: colors.line),
                    const Expanded(child: SizedBox.shrink()),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FactCell extends StatelessWidget {
  const new(this.fact);

  final Fact fact;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final valueStyle = fact.mono
        ? PeercatTypography.mono.copyWith(fontSize: 13.5, color: colors.ink)
        : text.bodyLarge!.copyWith(fontWeight: .w700, height: 1.25);
    return InkWell(
      onLongPress: () => Clipboard.setData(ClipboardData(text: fact.value)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 3,
          children: [
            Text(
              fact.label,
              style: text.bodySmall!.copyWith(color: colors.muted),
            ),
            Row(
              crossAxisAlignment: .end,
              children: [
                Expanded(
                  child:
                      fact.child ??
                      Text.rich(
                        TextSpan(
                          text: fact.value,
                          children: [
                            if (fact.note case final note?)
                              TextSpan(
                                text: '  $note',
                                style: text.bodySmall!.copyWith(
                                  color: colors.muted,
                                  fontWeight: .w500,
                                ),
                              ),
                          ],
                        ),
                        style: valueStyle,
                      ),
                ),
                if (fact.action case final action?)
                  TextButton(onPressed: fact.onAction, child: Text(action)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A round action with its name under it, as in the row under the numbers
/// of the details.
class CircleAction extends StatelessWidget {
  /// Creates the action.
  ///
  /// [icon] the icon.
  /// [label] the name.
  /// [onTap] called when tapped, or null when unavailable.
  const new({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  /// The icon.
  final IconData icon;

  /// The name.
  final String label;

  /// Called when tapped, or null when unavailable.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Opacity(
      opacity: onTap == null ? PeercatColors.disabledOpacity : 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.tile),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Column(
            spacing: 6,
            children: [
              Container(
                width: 52,
                height: 44,
                decoration: BoxDecoration(
                  color: colors.accentSoft,
                  borderRadius: BorderRadius.circular(Radii.button),
                ),
                child: Icon(icon, color: colors.accentText, fill: 1),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: .ellipsis,
                style: Theme.of(context).textTheme.bodySmall!
                    .copyWith(color: colors.ink, fontWeight: .w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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
            value == null || value - step < min ? null : value - step,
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

/// The large percentage of a transfer with its done and total sizes.
class ProgressHero extends StatelessWidget {
  /// Creates the numbers.
  ///
  /// [fraction] how much is done, from 0 to 1.
  /// [percentText] formats a share.
  /// [detail] the sizes after the percentage.
  /// [trailingLabel] the caption of the number on the right.
  /// [trailing] the number on the right, such as the time left.
  const new({
    required this.fraction,
    required this.percentText,
    required this.detail,
    this.trailingLabel,
    this.trailing,
    super.key,
  });

  /// How much is done, from 0 to 1.
  final double fraction;

  /// Formats a share.
  final String Function(double fraction) percentText;

  /// The sizes after the percentage.
  final String detail;

  /// The caption of the number on the right.
  final String? trailingLabel;

  /// The number on the right.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: .end,
      children: [
        LiveNumber(
          value: fraction,
          format: (value) => percentText(value).replaceAll(RegExp(r'\s?%'), ''),
          style: text.displayMedium,
        ),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            '%',
            style: text.titleMedium!.copyWith(color: colors.muted),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Text(
              detail,
              style: text.bodyMedium!.copyWith(color: colors.ink2),
            ),
          ),
        ),
        if (trailing case final trailing?)
          Column(
            crossAxisAlignment: .end,
            children: [
              if (trailingLabel case final label?)
                Text(
                  label,
                  style: text.bodySmall!.copyWith(color: colors.muted),
                ),
              trailing,
            ],
          ),
      ],
    );
  }
}
