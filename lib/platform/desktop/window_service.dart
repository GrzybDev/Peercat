import 'package:flutter/widgets.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart';

/// Controls the main window, which draws its own title bar.
class WindowService {
  /// Wraps the app's main window.
  ///
  /// [window] the native window Flutter renders into.
  new(Window window) : _window = window;

  final Window _window;

  /// Whether the window is maximised.
  final ValueNotifier<bool> maximized = ValueNotifier(false);

  /// Replaces the system title bar with the app's own.
  void start() {
    _window
      ..titleBarStyle = TitleBarStyle.hidden
      ..addListener((event) {
        if (event is WindowMaximizedEvent || event is WindowRestoredEvent) {
          maximized.value = _window.isMaximized;
        }
      });
    maximized.value = _window.isMaximized;
  }

  /// Minimises the window to the taskbar.
  void minimize() => _window.minimize();

  /// Maximises the window, or restores it when it is maximised.
  void toggleMaximized() =>
      _window.isMaximized ? _window.unmaximize() : _window.maximize();

  /// Tells Windows where the app's maximise button is, so resting the pointer
  /// on it opens the snap layouts.
  ///
  /// [bounds] the button in logical pixels of the window's content.
  void setMaximizeButtonBounds(Rect bounds) =>
      _window.setMaximizeButtonBounds(bounds.toNative());

  /// Closes the window, which ends the app.
  void quit() => _window.close();
}
