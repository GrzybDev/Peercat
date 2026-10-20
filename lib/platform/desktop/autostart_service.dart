import 'dart:io';

import 'package:nativeapi_flutter/nativeapi_flutter.dart';

/// Starts Peercat with the system, in the tray or with its window.
class AutostartService {
  new _(this._launchAtLogin);

  /// The launch argument that starts Peercat hidden in the tray; the Windows
  /// runner then never shows the window by itself.
  static const minimizedFlag = '--minimized';

  /// Creates the service for this executable, or returns null where the
  /// system offers no autostart.
  ///
  /// [hidden] whether Peercat starts in the tray.
  static AutostartService? create({required bool hidden}) {
    if (!LaunchAtLogin.isSupported()) return null;
    final launchAtLogin = LaunchAtLogin.createWithIdAndDisplayName(
      'dev.grzyb.peercat',
      'Peercat',
    );
    if (launchAtLogin == null) return null;
    return AutostartService._(launchAtLogin).._program(hidden: hidden);
  }

  final LaunchAtLogin _launchAtLogin;

  /// Whether Peercat starts with the system, also as set in the system's own
  /// startup settings.
  bool get isEnabled => _launchAtLogin.isEnabled;

  /// Turns starting with the system on or off.
  ///
  /// [enabled] whether Peercat should start with the system.
  /// Returns whether the system accepted the change.
  bool setEnabled({required bool enabled}) =>
      enabled ? _launchAtLogin.enable() : _launchAtLogin.disable();

  /// Chooses whether Peercat starts in the tray or with its window, and
  /// rewrites the system's entry when it exists.
  ///
  /// [hidden] whether Peercat starts in the tray.
  void setHidden({required bool hidden}) {
    _program(hidden: hidden);
    if (isEnabled) _launchAtLogin.enable();
  }

  // An AppImage mounts at a new place each run; the entry starts the file.
  void _program({required bool hidden}) => _launchAtLogin.setProgram(
    Platform.environment['APPIMAGE'] ?? Platform.resolvedExecutable,
    [if (hidden) minimizedFlag],
  );
}
