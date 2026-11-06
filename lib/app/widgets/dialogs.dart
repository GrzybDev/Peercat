import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Disposes the text controllers of a dialog once the dialog is gone, which
/// is after it pops: its fields still build while it fades out.
class DialogControllers extends StatefulWidget {
  /// Wraps the dialog.
  ///
  /// [controllers] the controllers the dialog's fields use.
  /// [child] the dialog.
  const new({required this.controllers, required this.child, super.key});

  /// The controllers the dialog's fields use.
  final List<TextEditingController> controllers;

  /// The dialog.
  final Widget child;

  @override
  State<DialogControllers> createState() => _DialogControllersState();
}

class _DialogControllersState extends State<DialogControllers> {
  @override
  void dispose() {
    for (final controller in widget.controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Asks for a text in a dialog.
///
/// [context] a context under the app's navigator.
/// [title] the dialog's title.
/// [text] the text the field starts with.
/// [confirm] the name of the button that takes the text, "Save" by default.
/// [width] the width of the dialog's content.
/// [keyboardType] the keyboard of the field.
/// [inputFormatters] what the field lets through.
/// [style] the field's text style.
/// [decoration] the field's decoration.
/// [submits] whether the Enter key takes the text as it is.
/// [error] why a text cannot be taken, or null when it can.
/// [below] builds what stands under the field, with a way to rebuild it.
///
/// Returns the text without surrounding spaces, or null when cancelled.
Future<String?> askText(
  BuildContext context, {
  required String title,
  String text = '',
  String? confirm,
  double width = 420,
  TextInputType? keyboardType,
  List<TextInputFormatter>? inputFormatters,
  TextStyle? style,
  InputDecoration decoration = const InputDecoration(),
  bool submits = false,
  String? Function(String text)? error,
  Widget Function(StateSetter setState)? below,
}) {
  final strings = AppLocalizations.of(context);
  final controller = TextEditingController(text: text);
  return showDialog<String>(
    context: context,
    builder: (context) => DialogControllers(
      controllers: [controller],
      child: StatefulBuilder(
        builder: (context, setState) {
          final problem = error?.call(controller.text);
          final field = TextField(
            controller: controller,
            autofocus: true,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            style: style,
            onChanged: (_) => setState(() {}),
            onSubmitted: submits
                ? (text) => Navigator.pop(context, text.trim())
                : null,
            decoration: decoration.copyWith(
              errorText: controller.text.isEmpty ? null : problem,
            ),
          );
          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: width,
              child: below == null
                  ? field
                  : Column(
                      mainAxisSize: .min,
                      spacing: 8,
                      children: [field, below(setState)],
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(strings.cancel),
              ),
              FilledButton(
                onPressed: problem != null
                    ? null
                    : () => Navigator.pop(context, controller.text.trim()),
                child: Text(confirm ?? strings.save),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Asks to confirm an action.
///
/// [context] a context under the app's navigator.
/// [title] the question.
/// [body] what the action does.
/// [action] the name of the confirming button.
/// [danger] whether the button shows that something is lost.
///
/// Returns whether the action was confirmed.
Future<bool> askConfirmation(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  bool danger = false,
}) async {
  final colors = PeercatColors.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(AppLocalizations.of(context).cancel),
        ),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: colors.bad,
                  foregroundColor: colors.onBad,
                )
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Opens a bottom sheet above the navigation.
///
/// [context] a context under the app's navigator.
/// [builder] builds the sheet.
/// [safeArea] whether the sheet stays out of the system's insets.
Future<T?> showSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  bool safeArea = true,
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: safeArea,
  builder: builder,
);

/// A sheet of actions under a title.
class ActionSheet extends StatelessWidget {
  /// Creates the sheet.
  ///
  /// [title] what the sheet is about.
  /// [subtitle] a line under the title.
  /// [children] the actions.
  const new({
    required this.title,
    required this.children,
    this.subtitle,
    super.key,
  });

  /// What the sheet is about.
  final String title;

  /// A line under the title.
  final String? subtitle;

  /// The actions.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        ListTile(
          title: Text(title, style: Theme.of(context).textTheme.headlineSmall),
          subtitle: subtitle == null
              ? null
              : Text(subtitle!, maxLines: 1, overflow: .ellipsis),
        ),
        ...children,
      ],
    ),
  );
}

/// An action of a sheet, which closes the sheet when tapped.
class SheetAction extends StatelessWidget {
  /// Creates the action.
  ///
  /// [icon] the action's icon.
  /// [title] the action's name.
  /// [onTap] called after the sheet closes, or null when unavailable.
  /// [subtitle] a line under the name.
  /// [color] the colour of the icon and the name.
  const new(
    this.icon,
    this.title,
    this.onTap, {
    this.subtitle,
    this.color,
    super.key,
  });

  /// The action's icon.
  final IconData icon;

  /// The action's name.
  final String title;

  /// Called after the sheet closes, or null when unavailable.
  final VoidCallback? onTap;

  /// A line under the name.
  final String? subtitle;

  /// The colour of the icon and the name.
  final Color? color;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: color),
    title: Text(title, style: TextStyle(color: color)),
    subtitle: subtitle == null ? null : Text(subtitle!),
    enabled: onTap != null,
    onTap: onTap == null
        ? null
        : () {
            Navigator.pop(context);
            onTap!();
          },
  );
}
