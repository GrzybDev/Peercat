import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/live_values.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/features/add/clipboard_suggestion.dart';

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

class _FactCell extends ConsumerWidget {
  const new(this.fact);

  final Fact fact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final valueStyle = fact.mono
        ? PeercatTypography.mono.copyWith(fontSize: 13.5, color: colors.ink)
        : text.bodyLarge!.copyWith(fontWeight: .w700, height: 1.25);
    return InkWell(
      onLongPress: () => copyToClipboard(ref, fact.value),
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

/// Titled sections of facts: side by side where a wide, low panel has room
/// for them, one under the other otherwise.
class FactSections extends StatelessWidget {
  /// Creates the sections.
  ///
  /// [sections] each section's title and facts, in reading order.
  /// [dense] whether they stand side by side where there is room.
  const new(this.sections, {this.dense = false, super.key});

  /// Each section's title and facts, in reading order.
  final List<(String, List<Fact>)> sections;

  /// Whether they stand side by side where there is room.
  final bool dense;

  // Below this width sections side by side leave their facts too narrow to
  // read, so they stack.
  static const _sideBySide = 760.0;

  @override
  Widget build(BuildContext context) {
    final stacked = Column(
      crossAxisAlignment: .stretch,
      children: [
        for (final (title, facts) in sections) ...[
          Overline(title),
          FactGrid(facts),
        ],
      ],
    );
    if (!dense) return stacked;
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth >= _sideBySide
          ? Row(
              crossAxisAlignment: .start,
              spacing: 16,
              children: [
                for (final (title, facts) in sections)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [Overline(title), FactGrid(facts)],
                    ),
                  ),
              ],
            )
          : stacked,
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
  /// [dimmed] whether it shows as unavailable while a tap still tells why.
  const new({
    required this.icon,
    required this.label,
    required this.onTap,
    this.dimmed = false,
    super.key,
  });

  /// The icon.
  final IconData icon;

  /// The name.
  final String label;

  /// Called when tapped, or null when unavailable.
  final VoidCallback? onTap;

  /// Whether it shows as unavailable while a tap still tells why.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Opacity(
      opacity: onTap == null || dimmed ? PeercatColors.disabledOpacity : 1,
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
