import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:peercat/platform/desktop/associations.dart';
import 'package:peercat/platform/desktop/global_shortcut.dart';
import 'package:peercat/platform/desktop/linux_associations.dart';
import 'package:peercat/platform/desktop/linux_tray_host.dart';
import 'package:peercat/platform/desktop/taskbar_service.dart';
import 'package:peercat/platform/desktop/tray_service.dart';
import 'package:peercat/platform/desktop/window_service.dart';
import 'package:peercat/platform/desktop/windows_associations.dart';
import 'package:peercat/platform/system_channel.dart';

/// The desktop integrations of Peercat on Windows and Linux, or null on a
/// phone.
final desktopServicesProvider = Provider<DesktopServices?>((ref) => null);

/// Peercat's registration for links and files with the desktop, or null on a
/// phone.
final associationsProvider = Provider<Associations?>(
  (ref) => ref.watch(desktopServicesProvider)?.associations,
);

/// The window, tray, taskbar and file associations of Peercat on Windows
/// and Linux.
class DesktopServices {
  new _({
    required this.window,
    required this.taskbar,
    required this.associations,
    required this.system,
  });

  /// Replaces the window's title bar and makes closing the window hide it to
  /// the tray; the tray icon is shown by the tray controller.
  ///
  /// [minimized] whether Peercat starts hidden in the tray.
  /// [system] the channel to the runner, which reports the system settings
  /// and each new taskbar button.
  factory start({required bool minimized, required SystemChannel system}) {
    final window = WindowManager.instance.getCurrent()!;
    final taskbar = TaskbarService(window);
    return DesktopServices._(
      window: WindowService(
        window,
        firstFrameRasterized:
            WidgetsBinding.instance.waitUntilFirstFrameRasterized,
        shown: !minimized,
        ownFrame: system.ownFrame,
      )..start(),
      taskbar: taskbar,
      associations: _associations(),
      system: system
        ..onTaskbarButtonCreated = taskbar.restore
        ..followSettings(),
    );
  }

  /// The main window.
  final WindowService window;

  /// The tray icon.
  final TrayService tray = TrayService();

  /// The taskbar button.
  final TaskbarService taskbar;

  /// The registration for magnet links, torrent files and link containers.
  final Associations associations;

  /// The system settings the engine does not report.
  final SystemChannel system;

  /// Whether a tray shows Peercat's icon on Linux, or null on Windows, whose
  /// tray always does.
  final LinuxTrayHost? trayHost = Platform.isLinux ? LinuxTrayHost() : null;

  /// Whether the tray shows Peercat's icon, so the hidden window can come
  /// back.
  bool get trayAvailable => trayHost?.available.value ?? true;

  /// The key combination that shows or hides the window from anywhere.
  final GlobalShortcut shortcut = GlobalShortcut();

  /// Runs as the app ends, such as to install a downloaded update; returns
  /// whether native work that cannot be stopped still runs, so the app must
  /// end at once.
  bool Function()? beforeQuit;

  /// Removes the tray icon and ends the app, also when [beforeQuit] fails.
  void quit() {
    var atOnce = false;
    try {
      atOnce = beforeQuit?.call() ?? false;
    } finally {
      tray.dispose();
      // The engine would wait for that work's isolate, and the process would
      // stay without window or tray, keeping the single instance's lock.
      if (atOnce) exit(0);
      window.quit();
    }
  }

  static Associations _associations() {
    final executable = Platform.resolvedExecutable;
    if (Platform.isWindows) return WindowsAssociations(executable);
    final environment = Platform.environment;
    return LinuxAssociations(
      // An AppImage mounts at a new place each run; the desktop runs the
      // file itself.
      executable: environment['APPIMAGE'] ?? executable,
      bundle: p.dirname(executable),
      dataHome:
          environment['XDG_DATA_HOME'] ??
          p.join(environment['HOME'] ?? '', '.local', 'share'),
    );
  }
}
