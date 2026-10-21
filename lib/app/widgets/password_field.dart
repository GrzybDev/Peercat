import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// A password field with a button that shows or hides what is typed.
class PasswordField extends StatefulWidget {
  /// Creates the field.
  ///
  /// [controller] holds the password.
  /// [hint] the text shown while the field is empty.
  /// [onSubmitted] called when the password is submitted from the keyboard.
  /// [focusNode] the field's focus.
  /// [autofocus] whether the field takes the focus when it appears.
  const new({
    required this.controller,
    this.hint,
    this.onSubmitted,
    this.focusNode,
    this.autofocus = false,
    super.key,
  });

  /// Holds the password.
  final TextEditingController controller;

  /// The text shown while the field is empty.
  final String? hint;

  /// Called when the password is submitted from the keyboard.
  final ValueChanged<String>? onSubmitted;

  /// The field's focus.
  final FocusNode? focusNode;

  /// Whether the field takes the focus when it appears.
  final bool autofocus;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      obscureText: !_visible,
      autocorrect: false,
      enableSuggestions: false,
      onSubmitted: widget.onSubmitted,
      autofillHints: const [AutofillHints.password],
      decoration: InputDecoration(
        hintText: widget.hint,
        suffixIcon: IconButton(
          tooltip: _visible ? strings.hidePassword : strings.showPassword,
          onPressed: () => setState(() => _visible = !_visible),
          icon: Icon(
            _visible
                ? Symbols.visibility_off_rounded
                : Symbols.visibility_rounded,
          ),
        ),
      ),
    );
  }
}
