import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart';

/// A native window that keeps its state in memory and records where it
/// appeared on the screen.
class FakeWindow extends Fake implements Window {
  /// Creates a hidden window.
  ///
  /// [_bounds] the window's place, also its restored place while maximised.
  new(this._bounds);

  /// The calls that change the taskbar, show, hide or focus the window.
  final calls = <String>[];

  /// Each place the window appeared at on the screen, in order.
  final seen = <(Rectangle, {bool maximized})>[];

  final _listeners = <int, FutureOr<void> Function(WindowEvent)>{};
  int _added = 0;
  Rectangle _bounds;
  bool _visible = false;
  bool _cloaked = false;
  (Rectangle, {bool maximized})? _onScreen;

  /// Whether the window is maximised.
  bool maximized = false;

  /// Whether the window stays above other windows.
  bool onTop = false;

  /// Whether the window has a taskbar button.
  bool inTaskbar = true;

  /// The title bar style the app chose, or null for the system's.
  TitleBarStyle? titleBar;

  /// Where the app last said its maximise button is, in logical pixels of
  /// the window's content.
  Rectangle? maximizeButton;

  /// How many listeners follow the window's events.
  int get listeners => _listeners.length;

  /// Keeps the window off the screen while it is shown, or brings it back,
  /// as DWM's cloak does.
  ///
  /// [cloaked] whether the window is kept off the screen.
  void cloak({required bool cloaked}) {
    _cloaked = cloaked;
    _changed();
  }

  /// Sends an event to every listener.
  ///
  /// [event] the event.
  void emit(WindowEvent event) {
    for (final listener in [..._listeners.values]) {
      unawaited(Future.sync(() => listener(event)));
    }
  }

  void _changed() {
    final now = _visible && !_cloaked ? (_bounds, maximized: maximized) : null;
    if (now != null && now != _onScreen) seen.add(now);
    _onScreen = now;
  }

  @override
  ListenerId addListener(FutureOr<void> Function(WindowEvent) callback) {
    _listeners[++_added] = callback;
    return _added;
  }

  @override
  bool removeListener(ListenerId listenerId) =>
      _listeners.remove(listenerId) != null;

  @override
  set titleBarStyle(TitleBarStyle value) => titleBar = value;

  @override
  bool get isMaximized => maximized;

  // Hidden, nativeapi keeps the request and shows the window maximised.
  @override
  void maximize() {
    maximized = true;
    _changed();
  }

  @override
  Rectangle get bounds => _bounds;

  @override
  set bounds(Rectangle value) {
    _bounds = value;
    _changed();
  }

  @override
  set contentBounds(Rectangle value) => bounds = value;

  @override
  set isAlwaysOnTop(bool value) => onTop = value;

  @override
  set isVisibleInTaskbar(bool value) {
    inTaskbar = value;
    if (value) calls.add('visible in taskbar');
  }

  @override
  void show() {
    calls.add('show');
    _visible = true;
    _changed();
  }

  // Shown this way, a maximised window is restored.
  @override
  void showInactive() {
    _visible = true;
    maximized = false;
    _changed();
  }

  @override
  void hide() {
    calls.add('hide');
    _visible = false;
    _changed();
  }

  @override
  void focus() => calls.add('focus');

  @override
  bool setMaximizeButtonBounds(Rectangle bounds) {
    maximizeButton = bounds;
    return true;
  }
}
