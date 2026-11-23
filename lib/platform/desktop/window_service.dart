import 'dart:async';
import 'dart:ffi' hide Size;
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:flutter/widgets.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart';
import 'package:win32/win32.dart'
    show DWMWA_CLOAK, DwmSetWindowAttribute, FALSE, HWND, TRUE;

/// How the main window shows.
enum WindowMode {
  /// The full app with its title bar.
  full,

  /// A small window above the tray icon, which hides when the user turns
  /// elsewhere.
  compact,
}

/// Shows and hides the main window, which draws its own title bar; closing it
/// keeps Peercat running in the tray.
class WindowService {
  /// Wraps the app's main window.
  ///
  /// [window] the native window Flutter renders into.
  /// [_firstFrameRasterized] completes once the first frame is rasterised.
  /// [shown] whether the window starts shown rather than in the tray.
  /// [ownFrame] whether the app draws the title bar and the frame.
  /// [cloak] keeps the shown window off the screen, or brings it back; DWM's
  /// cloak by default.
  new(
    Window window, {
    required this._firstFrameRasterized,
    bool shown = true,
    this.ownFrame = true,
    void Function({required bool cloaked})? cloak,
  }) : _window = window,
       _cloak = cloak ?? (({required cloaked}) => _dwmCloak(window, cloaked)),
       visible = ValueNotifier(shown),
       shownOnce = ValueNotifier(shown);

  /// The compact window's size, in logical pixels.
  static const compactSize = Size(380, 600);

  // The gap between the compact window and the taskbar or a screen edge.
  static const _margin = 12.0;

  final Window _window;
  final Future<void> _firstFrameRasterized;
  final void Function({required bool cloaked}) _cloak;
  bool _quitting = false;
  Rectangle? _fullBounds;
  bool _fullMaximized = false;
  DateTime? _compactHiddenAt;
  ListenerId? _listener;

  /// Whether the app draws the title bar and the frame, rather than the
  /// system.
  final bool ownFrame;

  /// Whether the window is maximised.
  final ValueNotifier<bool> maximized = ValueNotifier(false);

  /// Whether the window is shown rather than hidden in the tray.
  final ValueNotifier<bool> visible;

  /// Whether the window has shown since Peercat started; started in the
  /// tray, it has not until the user opens it.
  final ValueNotifier<bool> shownOnce;

  /// Whether the window shows the full app or the compact tray window.
  final ValueNotifier<WindowMode> mode = ValueNotifier(.full);

  /// Decides what closing the window does; until the app sets it, closing
  /// hides the window to the tray.
  VoidCallback? onCloseRequested;

  /// Whether the compact window hid a moment ago because the user clicked
  /// elsewhere, such as on the tray icon that would open it again.
  bool get justHidCompact =>
      _compactHiddenAt != null &&
      DateTime.now().difference(_compactHiddenAt!) <
          const Duration(milliseconds: 400);

  /// Replaces the system title bar with the app's own and hands closing the
  /// window to [onCloseRequested].
  void start() {
    if (ownFrame) _window.titleBarStyle = TitleBarStyle.hidden;
    maximized.value = _window.isMaximized;
    // nativeapi hooks window events of every program as soon as it starts;
    // they wake Peercat at each move of the mouse or a window elsewhere. The
    // hooks go with the last listener, so a hidden start listens once to let
    // go.
    _listen();
    if (!visible.value) _unlisten();
  }

  void _listen() {
    _listener ??= _window.addListener((event) {
      switch (event) {
        case WindowCloseRequestedEvent(:final request) when !_quitting:
          request.cancel();
          close();
        case WindowMaximizedEvent() || WindowRestoredEvent():
          maximized.value = _window.isMaximized;
        case WindowBlurredEvent() when mode.value == .compact:
          _compactHiddenAt = DateTime.now();
          hideToTray();
        default:
      }
    });
  }

  // Hidden, the window needs no events: the user can neither close nor
  // resize it, and the tray brings it back.
  void _unlisten() {
    if (_listener case final listener?) _window.removeListener(listener);
    _listener = null;
  }

  /// Brings the full window to the front, also from the tray or the compact
  /// window, once the first frame is rasterised.
  Future<void> show() async {
    // Under --minimized a launch or a tray click can come before the first
    // frame, and a window shown then presents a surface never drawn to.
    await _firstFrameRasterized;
    _listen();
    // Out of sight, the window takes its full place and page, and shows with
    // them from its first frame.
    if (mode.value == .compact) _window.hide();
    _leaveCompact();
    if (_fullMaximized) {
      _fullMaximized = false;
      // Hidden, it shows maximised rather than first at its restored size.
      _window.maximize();
    }
    _window
      ..isVisibleInTaskbar = true
      ..show()
      ..focus();
    visible.value = true;
    shownOnce.value = true;
  }

  /// Shows the compact window next to the tray icon.
  ///
  /// [anchor] the tray icon's place on the screen, in logical pixels.
  /// [workArea] the part of that screen that the taskbar leaves free.
  Future<void> showCompact({
    required Rectangle anchor,
    required Rectangle workArea,
  }) async {
    await _firstFrameRasterized;
    _listen();
    if (mode.value == .full) {
      _fullMaximized = _window.isMaximized;
      if (_fullMaximized) {
        // Only showing a window takes it out of the maximised state; cloaked,
        // it does not appear at its full place on the way, and inactive, it
        // leaves the focus where it is.
        _cloak(cloaked: true);
        _window
          ..showInactive()
          ..hide();
        _cloak(cloaked: false);
      }
      _fullBounds = _window.bounds;
    }
    mode.value = .compact;
    _window
      ..isVisibleInTaskbar = false
      ..isAlwaysOnTop = true
      // The window's bounds take in its invisible resize borders.
      ..contentBounds = compactBounds(anchor: anchor, workArea: workArea)
      ..show()
      ..focus();
    visible.value = true;
    shownOnce.value = true;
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
    // Hidden, the window takes back its full size for the next show.
    _leaveCompact();
    _unlisten();
    visible.value = false;
  }

  /// Closes the window as the user's close does: the way the app decided.
  void close() => mode.value == .compact
      ? hideToTray()
      : (onCloseRequested ?? hideToTray)();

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

  void _leaveCompact() {
    if (mode.value != .compact) return;
    _window.isAlwaysOnTop = false;
    if (_fullBounds case final bounds?) _window.bounds = bounds;
    mode.value = .full;
  }

  /// Where the compact window goes: above the tray icon, or below it when
  /// the taskbar is at the top, inside the free part of the screen.
  ///
  /// [anchor] the tray icon's place on the screen.
  /// [workArea] the part of the screen the taskbar leaves free.
  static Rectangle compactBounds({
    required Rectangle anchor,
    required Rectangle workArea,
  }) {
    final width = math.min(compactSize.width, workArea.width - 2 * _margin);
    final height = math.min(compactSize.height, workArea.height - 2 * _margin);
    final x = (anchor.x + anchor.width / 2 - width / 2).clamp(
      workArea.x + _margin,
      workArea.x + workArea.width - width - _margin,
    );
    final below =
        anchor.y + anchor.height / 2 < workArea.y + workArea.height / 2;
    final y = below
        ? workArea.y + _margin
        : workArea.y + workArea.height - height - _margin;
    return Rectangle(x: x, y: y, width: width, height: height);
  }

  static void _dwmCloak(Window window, bool cloaked) => using((arena) {
    final value = arena<Int32>()..value = cloaked ? TRUE : FALSE;
    DwmSetWindowAttribute(
      HWND(window.nativeObject),
      DWMWA_CLOAK,
      value,
      sizeOf<Int32>(),
    );
  });
}
