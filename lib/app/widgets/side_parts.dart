import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';

/// A desktop page of parts: their list at the side and the chosen part
/// beside it, which switches in place, without a page transition.
class SideParts<T> extends StatefulWidget {
  /// Creates the page.
  ///
  /// [parts] the value, icon and name of each part.
  /// [initial] the part shown first.
  /// [builder] builds the chosen part's contents under its name.
  /// [title] the name above the list.
  /// [below] what the list holds after the parts.
  const new({
    required this.parts,
    required this.initial,
    required this.builder,
    required this.below,
    this.title,
    super.key,
  });

  /// The value, icon and name of each part.
  final List<(T, Widget, String)> parts;

  /// The part shown first.
  final T initial;

  /// Builds the chosen part's contents under its name.
  final List<Widget> Function(T part) builder;

  /// The name above the list.
  final String? title;

  /// What the list holds after the parts.
  final List<Widget> below;

  @override
  State<SideParts<T>> createState() => _SidePartsState<T>();
}

class _SidePartsState<T> extends State<SideParts<T>> {
  late T _chosen = widget.initial;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final parts = widget.parts;
    final (part, _, name) = parts.firstWhere(
      (entry) => entry.$1 == _chosen,
      orElse: () => parts.first,
    );
    return Row(
      crossAxisAlignment: .stretch,
      children: [
        Material(
          color: colors.surface,
          child: SizedBox(
            width: 248,
            child: ListView(
              padding: const EdgeInsets.all(10),
              children: [
                if (widget.title case final title?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
                    child: Text(title, style: text.titleLarge),
                  ),
                for (final (value, icon, name) in parts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: ListTile(
                      dense: true,
                      selected: value == part,
                      selectedTileColor: colors.accentSoft,
                      selectedColor: colors.accentText,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Radii.field),
                      ),
                      leading: icon,
                      title: Text(name),
                      onTap: () => setState(() => _chosen = value),
                    ),
                  ),
                ...widget.below,
              ],
            ),
          ),
        ),
        VerticalDivider(width: 1, thickness: 1, color: colors.line),
        Expanded(
          child: AnimatedSwitcher(
            duration: motion(context, Motion.toggle * 2),
            child: ListView(
              key: ValueKey(part),
              padding: const EdgeInsets.fromLTRB(28, 22, 28, 28),
              children: [
                Align(
                  alignment: AlignmentDirectional.topStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        Text(name, style: text.headlineSmall),
                        ...widget.builder(part),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
