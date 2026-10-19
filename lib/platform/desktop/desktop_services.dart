import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/tray_service.dart';
import 'package:peercat/platform/desktop/window_service.dart';

/// The desktop integrations of Peercat on Windows, or null elsewhere.
final desktopServicesProvider = Provider<DesktopServices?>((ref) => null);

/// The window and tray of Peercat on Windows.
class DesktopServices {
  new _({required this.window, required this.tray});

  /// Shows the tray icon and makes closing the window hide it to the tray.
  ///
  /// [strings] texts in the user's language.
  factory start({required AppLocalizations strings}) {
    late final DesktopServices services;
    final window = WindowService(WindowManager.instance.getCurrent()!)..start();
    final tray = TrayService()
      ..start(
        tooltip: strings.appTitle,
        openLabel: strings.trayOpen,
        quitLabel: strings.trayQuit,
        onOpen: window.show,
        onQuit: () => services.quit(),
      );
    return services = DesktopServices._(window: window, tray: tray);
  }

  /// The main window.
  final WindowService window;

  /// The tray icon.
  final TrayService tray;

  /// Removes the tray icon and ends the app.
  void quit() {
    tray.dispose();
    window.quit();
  }
}
