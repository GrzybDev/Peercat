import 'package:flutter/services.dart';

/// Peercat's checks of the servers in the background on Android, which the
/// system's WorkManager runs: whether they come, and what answers them.
class BackgroundChecks {
  static const _channel = MethodChannel('dev.grzyb.peercat/background');

  /// Sets how often the system checks the servers, or stops it; the
  /// schedule changes only when this does.
  ///
  /// [every] the time between checks, or null for none.
  Future<void> plan(Duration? every) =>
      _channel.invokeMethod<void>('plan', _minutes(every));

  /// Answers the checks the system asks the running app for.
  ///
  /// [check] fetches the servers' state and returns when to check again, or
  /// null for never.
  void answer(Future<Duration?> Function() check) =>
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'check') throw MissingPluginException();
        return _minutes(await check());
      });

  /// Reports a check run in an engine of its own, which ends the engine.
  ///
  /// [next] when to check again, or null for never.
  Future<void> checked(Duration? next) =>
      _channel.invokeMethod<void>('checked', _minutes(next));

  static int _minutes(Duration? next) => next?.inMinutes ?? 0;
}
