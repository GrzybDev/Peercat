import 'package:material_ui/material_ui.dart';

/// The arrangement of the app's chrome for the window's width.
enum AppLayout {
  /// A phone or a narrow window: bottom navigation, pages one at a time.
  phone,

  /// A compact desktop window: a rail of icons, two columns.
  compact,

  /// A wide desktop window: a rail with labels, a grid of widgets.
  wide;

  /// The layout for the width around [context].
  ///
  /// [context] a context under the app's media query.
  static AppLayout of(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < 800) return phone;
    if (width < 1280) return compact;
    return wide;
  }

  /// Whether the layout is one of a desktop window.
  bool get isDesktop => this != phone;
}
