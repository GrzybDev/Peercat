import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart';

/// Shows and hides the main window, which draws its own title bar; closing it
/// keeps Peercat running in the tray.
class WindowService {
  /// Wraps the app's main window.
  ///
  /// [window] the native window Flutter renders into.
  /// [_firstFrameRasterized] completes once the first frame is rasterised.
  /// [shown] whether the window starts shown rather than in the tray.
  new(Window window, {required this._firstFrameRasterized, bool shown = true})
    : _window = window,
      visible = ValueNotifier(shown);

  final Window _window;
  final Future<void> _firstFrameRasterized;
  bool _quitting = false;

  /// Whether the window is maximised.
  final ValueNotifier<bool> maximized = ValueNotifier(false);

  /// Whether the window is shown rather than hidden in the tray.
  final ValueNotifier<bool> visible;

  /// Decides what closing the window does; until the app sets it, closing
  /// hides the window to the tray.
  VoidCallback? onCloseRequested;

  /// Replaces the system title bar with the app's own and hands closing the
  /// window to [onCloseRequested].
  void start() {
    _window
      ..titleBarStyle = TitleBarStyle.hidden
      ..addListener((event) {
        switch (event) {
          case WindowCloseRequestedEvent(:final request) when !_quitting:
            request.cancel();
            (onCloseRequested ?? hideToTray)();
          case WindowMaximizedEvent() || WindowRestoredEvent():
            maximized.value = _window.isMaximized;
          default:
        }
      });
    maximized.value = _window.isMaximized;
  }

  /// Brings the window to the front, also from the tray, once the first frame
  /// is rasterised.
  Future<void> show() async {
    // Under --minimized a launch or a tray click can come before the first
    // frame, and a window shown then presents a surface never drawn to.
    await _firstFrameRasterized;
    _window
      ..isVisibleInTaskbar = true
      ..show()
      ..focus();
    visible.value = true;
  }

  /// Hides the window to the tray when the user has it in front, otherwise
  /// brings it there.
  void toggle() {
    if (visible.value && _window.isFocused && !_window.isMinimized) {
      hideToTray();
    } else {
      unawaited(show());
    }
  }

  /// Hides the window and its taskbar button; the tray icon stays.
  void hideToTray() {
    _window
      ..hide()
      ..isVisibleInTaskbar = false;
    visible.value = false;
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

  /// Closes the window for good, which ends the app.
  void quit() {
    _quitting = true;
    _window.close();
  }
}
