import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Android's live mode, or null elsewhere.
final liveModeProvider = Provider<LiveMode?>((ref) => null);

/// Android's live mode: a foreground service keeps Peercat's engine, with
/// its sessions and notifications, running while the app is not in front.
///
/// It takes no wake lock, so it watches while the screen is on; Android
/// ends it after six hours a day.
class LiveMode {
  static const _channel = MethodChannel('dev.grzyb.peercat/live');

  /// Whether the service runs.
  final ValueNotifier<bool> running = ValueNotifier(false);

  /// Whether the network is metered, so that polls come less often.
  final ValueNotifier<bool> metered = ValueNotifier(false);

  /// Follows the service as it starts and ends and its network changes.
  ///
  /// [onStopped] called when the user stops the service from its
  /// notification.
  void follow({required VoidCallback onStopped}) =>
      _channel.setMethodCallHandler((call) async {
        switch (call.method) {
          case 'state':
            final state = Map<String, Object?>.from(call.arguments as Map);
            running.value = state['running'] == true;
            metered.value = state['metered'] == true;
          case 'stopped':
            onStopped();
          default:
            throw MissingPluginException();
        }
      });

  /// Starts the service with its notification, or updates the notification.
  ///
  /// [channel] the name of the notifications' channel.
  /// [title] the notification's title.
  /// [body] the notification's text.
  /// [stop] the label of the notification's stop button.
  /// Returns false when Android refused to start the service.
  Future<bool> show({
    required String channel,
    required String title,
    required String body,
    required String stop,
  }) async {
    try {
      await _channel.invokeMethod<void>('show', {
        'channel': channel,
        'title': title,
        'body': body,
        'stop': stop,
      });
      return true;
    } on PlatformException {
      return false;
    }
  }

  /// Stops the service.
  Future<void> stop() => _channel.invokeMethod<void>('stop');
}
