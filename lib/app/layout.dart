import 'package:material_ui/material_ui.dart';

/// The arrangement of the app's chrome for the window's width.
enum AppLayout {
  /// A phone or a narrow window: bottom navigation, pages one at a time.
  phone,

  /// A compact desktop window: a rail of icons, two columns.
  compact,

  /// A wide desktop window: a rail with labels, a grid of widgets.
  wide;

  /// The layout for a window [width] logical pixels wide.
  ///
  /// [width] the window's width.
  static AppLayout forWidth(double width) {
    if (width < 800) return phone;
    if (width < 1280) return compact;
    return wide;
  }

  /// The layout around [context]; its widget rebuilds when the window
  /// crosses a breakpoint, not at every pixel of a resize.
  ///
  /// [context] a context under [AppLayoutScope].
  static AppLayout of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLayoutScope>()!.layout;

  /// Whether the layout is one of a desktop window.
  bool get isDesktop => this != phone;
}

/// Hands the layout for the window's width to the widgets below.
class AppLayoutScope extends InheritedWidget {
  /// Creates the scope.
  ///
  /// [layout] the layout for the window's width.
  /// [child] the app.
  const new({required this.layout, required super.child, super.key});

  /// The layout for the window's width.
  final AppLayout layout;

  @override
  bool updateShouldNotify(AppLayoutScope oldWidget) =>
      layout != oldWidget.layout;
}
