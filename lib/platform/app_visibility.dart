import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether Peercat runs on a desktop operating system.
bool get desktopPlatform => switch (defaultTargetPlatform) {
  .windows || .linux || .macOS => true,
  .android || .iOS || .fuchsia => false,
};

/// Whether Peercat is in front of the user: its window shown and not
/// minimised on a desktop, the app resumed on a phone.
///
/// Every schedule, poll and animation follows this one value.
class AppVisibility extends ValueNotifier<bool> {
  /// Follows the app's lifecycle and, on a desktop, the window.
  ///
  /// [_window] whether the desktop window is shown rather than hidden in the
  /// tray, which the lifecycle does not tell.
  new({this._window}) : super(false) {
    _window?.addListener(_update);
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _update());
    _update();
  }

  final ValueListenable<bool>? _window;
  late final AppLifecycleListener _lifecycle;

  void _update() {
    final state = WidgetsBinding.instance.lifecycleState;
    value =
        (_window?.value ?? true) &&
        state != AppLifecycleState.hidden &&
        state != AppLifecycleState.paused &&
        state != AppLifecycleState.detached;
  }

  @override
  void dispose() {
    _window?.removeListener(_update);
    _lifecycle.dispose();
    super.dispose();
  }
}

/// Whether Peercat is in front of the user.
final appVisibilityProvider = Provider<ValueListenable<bool>>((ref) {
  final visibility = AppVisibility();
  ref.onDispose(visibility.dispose);
  return visibility;
});
