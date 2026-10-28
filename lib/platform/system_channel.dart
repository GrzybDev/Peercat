import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/domain/intake_item.dart';

/// Talks to Peercat's own code in the platform runner: the links and files
/// that later launches or the system hand over, the system settings that the
/// engine does not report and the creation of the taskbar button.
class SystemChannel {
  static const _channel = MethodChannel('dev.grzyb.peercat/system');

  void Function(List<IntakeItem> items)? _onIntake;

  /// Whether Windows asks for reduced motion ("Animation effects" off), which
  /// its Flutter engine does not report; false until the runner answers.
  final ValueNotifier<bool> reducedMotion = ValueNotifier(false);

  /// Whether the taskbar, and with it the tray, is dark; true until the
  /// runner answers.
  final ValueNotifier<bool> darkTaskbar = ValueNotifier(true);

  /// Whether the window can draw its own frame; on Linux it needs a
  /// compositor for the transparent margin around the window.
  bool ownFrame = true;

  /// Called each time Windows creates Peercat's taskbar button: when the
  /// window first shows, comes back from the tray or Explorer restarts.
  VoidCallback? onTaskbarButtonCreated;

  /// Asks the runner for the system settings once and follows their changes.
  void followSettings() => unawaited(readSettings());

  /// Asks the runner for the system settings and follows their changes.
  Future<void> readSettings() async {
    _channel.setMethodCallHandler(_handle);
    _apply(await _channel.invokeMapMethod<String, Object?>('settings'));
  }

  /// Starts receiving what the system hands over; the runner holds what
  /// arrives earlier until then.
  ///
  /// [onIntake] called with the links and files of each later launch, also
  /// with none, and with what another app opens or shares with Peercat.
  Future<void> receiveIntake(void Function(List<IntakeItem> items) onIntake) {
    _onIntake = onIntake;
    _channel.setMethodCallHandler(_handle);
    return _channel.invokeMethod<void>('ready');
  }

  /// Offers Peercat to other apps for the kinds of links and files that are
  /// switched on, and for nothing else.
  ///
  /// [kinds] the kinds switched on.
  Future<void> offerKinds(Iterable<IntakeKind> kinds) => _channel
      .invokeMethod<void>('offerKinds', [for (final kind in kinds) kind.name]);

  Future<void> _handle(MethodCall call) async {
    switch (call.method) {
      case 'launch':
        _onIntake?.call(
          IntakeItem.parseAll(List<String>.from(call.arguments as List)),
        );
      case 'share':
        _onIntake?.call([SharedText(call.arguments as String)]);
      case 'settings':
        _apply(
          Map<String, Object?>.from(call.arguments as Map<Object?, Object?>),
        );
      case 'taskbarButtonCreated':
        onTaskbarButtonCreated?.call();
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
