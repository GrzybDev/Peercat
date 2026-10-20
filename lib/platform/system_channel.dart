import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Talks to Peercat's own code in the platform runner: the links and files
/// that later launches or the system hand over, and the system settings that
/// the engine does not report.
class SystemChannel {
  static const _channel = MethodChannel('dev.grzyb.peercat/system');

  void Function(List<String> arguments)? _onLaunch;

  /// Whether Windows asks for reduced motion ("Animation effects" off), which
  /// its Flutter engine does not report; false until the runner answers.
  final ValueNotifier<bool> reducedMotion = ValueNotifier(false);

  /// Whether the taskbar, and with it the tray, is dark; true until the
  /// runner answers.
  final ValueNotifier<bool> darkTaskbar = ValueNotifier(true);

  /// Whether the window can draw its own frame; on Linux it needs a
  /// compositor for the transparent margin around the window.
  bool ownFrame = true;

  /// Asks the runner for the system settings once and follows their changes.
  void followSettings() => unawaited(readSettings());

  /// Asks the runner for the system settings and follows their changes.
  Future<void> readSettings() async {
    _channel.setMethodCallHandler(_handle);
    _apply(await _channel.invokeMapMethod<String, Object?>('settings'));
  }

  /// Starts receiving launches; the runner holds those that arrive earlier
  /// until then.
  ///
  /// [onLaunch] called with the arguments of each launch: links, paths of
  /// files and options.
  Future<void> receiveLaunches(void Function(List<String> arguments) onLaunch) {
    _onLaunch = onLaunch;
    _channel.setMethodCallHandler(_handle);
    return _channel.invokeMethod<void>('ready');
  }

  Future<void> _handle(MethodCall call) async {
    switch (call.method) {
      case 'launch':
        _onLaunch?.call(List<String>.from(call.arguments as List<Object?>));
      case 'settings':
        _apply(
          Map<String, Object?>.from(call.arguments as Map<Object?, Object?>),
        );
      default:
        throw MissingPluginException();
    }
  }

  void _apply(Map<String, Object?>? settings) {
    if (settings == null) return;
    if (settings['reducedMotion'] case final bool reduced) {
      reducedMotion.value = reduced;
    }
    if (settings['darkTaskbar'] case final bool dark) darkTaskbar.value = dark;
    if (settings['ownFrame'] case final bool own) ownFrame = own;
  }
}
