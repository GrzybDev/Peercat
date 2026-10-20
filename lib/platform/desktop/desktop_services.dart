import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/autostart_service.dart';
import 'package:peercat/platform/desktop/taskbar_service.dart';
import 'package:peercat/platform/desktop/tray_service.dart';
import 'package:peercat/platform/desktop/window_service.dart';
import 'package:peercat/platform/desktop/windows_associations.dart';
import 'package:peercat/platform/system_channel.dart';

/// The desktop integrations of Peercat on Windows, or null elsewhere.
final desktopServicesProvider = Provider<DesktopServices?>((ref) => null);

/// The window, tray, taskbar, autostart and file associations of Peercat on
/// Windows.
class DesktopServices {
  new _({
    required this.window,
    required this.taskbar,
    required this.associations,
    required this.system,
  });

  /// Replaces the window's title bar and makes closing the window hide it to
  /// the tray; the tray icon waits for [startTray].
  ///
  /// [minimized] whether Peercat starts hidden in the tray.
  /// [system] the channel to the runner, which reports the system settings.
  factory start({required bool minimized, required SystemChannel system}) =>
      DesktopServices._(
        window: WindowService(
          WindowManager.instance.getCurrent()!,
          firstFrameRasterized:
              WidgetsBinding.instance.waitUntilFirstFrameRasterized,
          shown: !minimized,
        )..start(),
        taskbar: TaskbarService(),
        associations: WindowsAssociations(Platform.resolvedExecutable),
        system: system..followSettings(),
      );

  /// The main window.
  final WindowService window;

  /// The tray icon.
  final TrayService tray = TrayService();

  /// The taskbar button.
  final TaskbarService taskbar;

  /// The registration for magnet links, torrent files and link containers.
  final WindowsAssociations associations;

  /// The system settings the engine does not report.
  final SystemChannel system;

  /// Starting with the system, or null where the system offers none; set up
  /// on first use.
  late final AutostartService? autostart = AutostartService.create();

  /// Shows the tray icon with its menu.
  ///
  /// [strings] texts in the user's language.
  void startTray({required AppLocalizations strings}) => tray.start(
    tooltip: strings.appTitle,
    openLabel: strings.trayOpen,
    quitLabel: strings.trayQuit,
    onOpen: window.show,
    onQuit: quit,
  );

  /// Removes the tray icon and ends the app.
  void quit() {
    tray.dispose();
    window.quit();
  }
}
