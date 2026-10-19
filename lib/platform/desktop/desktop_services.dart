import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/autostart_service.dart';
import 'package:peercat/platform/desktop/tray_service.dart';
import 'package:peercat/platform/desktop/window_service.dart';
import 'package:peercat/platform/desktop/windows_associations.dart';

/// The desktop integrations of Peercat on Windows, or null elsewhere.
final desktopServicesProvider = Provider<DesktopServices?>((ref) => null);

/// The window, tray, autostart and file associations of Peercat on Windows.
class DesktopServices {
  new _({
    required this.window,
    required this.tray,
    required this.associations,
    required this.autostart,
  });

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
    return services = DesktopServices._(
      window: window,
      tray: tray,
      associations: WindowsAssociations(Platform.resolvedExecutable),
      autostart: AutostartService.create(),
    );
  }

  /// The main window.
  final WindowService window;

  /// The tray icon.
  final TrayService tray;

  /// The registration for magnet links, torrent files and link containers.
  final WindowsAssociations associations;

  /// Starting with the system, or null where the system offers none.
  final AutostartService? autostart;

  /// Removes the tray icon and ends the app.
  void quit() {
    tray.dispose();
    window.quit();
  }
}
