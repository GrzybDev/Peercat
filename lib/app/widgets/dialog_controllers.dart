import 'package:material_ui/material_ui.dart';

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
