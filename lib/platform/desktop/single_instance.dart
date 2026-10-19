import 'package:flutter/services.dart';

/// Receives the launches that the Windows runner hands over to the running
/// Peercat instead of starting another one.
class SingleInstance {
  static const _channel = MethodChannel('dev.grzyb.peercat/single_instance');

  /// Starts receiving later launches; the runner holds those that arrive
  /// earlier until then.
  ///
  /// [onLaunch] called with the command-line arguments of each later launch.
  Future<void> listen(void Function(List<String> arguments) onLaunch) {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'launch') throw MissingPluginException();
      onLaunch(List<String>.from(call.arguments as List<Object?>));
    });
    return _channel.invokeMethod<void>('ready');
  }
}
