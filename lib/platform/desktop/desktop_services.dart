import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart';
import 'package:peercat/platform/desktop/window_service.dart';

/// The desktop integrations of Peercat on Windows, or null elsewhere.
final desktopServicesProvider = Provider<DesktopServices?>((ref) => null);

/// The window of Peercat on Windows.
class DesktopServices {
  new _({required this.window});

  /// Gives the window the app's own title bar.
  factory start() {
    final window = WindowService(WindowManager.instance.getCurrent()!)..start();
    return DesktopServices._(window: window);
  }

  /// The main window.
  final WindowService window;
}
