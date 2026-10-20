import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Whether Windows asks for reduced motion ("Animation effects" off), which
/// its Flutter engine does not report.
class SystemMotion {
  static const _channel = MethodChannel('dev.grzyb.peercat/motion');

  /// Whether motion is reduced; false until the runner answers.
  final ValueNotifier<bool> reduced = ValueNotifier(false);

  /// Asks the runner once and follows later changes of the setting.
  void start() {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'changed') throw MissingPluginException();
      reduced.value = call.arguments == true;
    });
    unawaited(
      _channel
          .invokeMethod<bool>('reduced')
          .then((value) => reduced.value = value ?? false),
    );
  }
}
