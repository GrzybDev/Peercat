import 'dart:io';

import 'package:nativeapi_flutter/nativeapi_flutter.dart';

/// Starts Peercat with the system, hidden in the tray.
class AutostartService {
  new _(this._launchAtLogin);

  // The Windows runner reads this flag and keeps the window hidden.
  static const _minimizedFlag = '--minimized';

  /// Creates the service for this executable, or returns null where the
  /// system offers no autostart.
  static AutostartService? create() {
    if (!LaunchAtLogin.isSupported()) return null;
    final launchAtLogin = LaunchAtLogin.createWithIdAndDisplayName(
      'dev.grzyb.peercat',
      'Peercat',
    );
    if (launchAtLogin == null) return null;
    launchAtLogin.setProgram(Platform.resolvedExecutable, const [
      _minimizedFlag,
    ]);
    return AutostartService._(launchAtLogin);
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
}
