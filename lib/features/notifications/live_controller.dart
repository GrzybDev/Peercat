import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:peercat/platform/mobile/live_mode.dart';
import 'package:peercat/platform/notifications/notification_service.dart';

/// Runs live mode while the user wants it, notifications may show and
/// something is underway, and keeps its notification telling what
/// downloads.
///
/// The service starts only while Peercat is in front, as Android allows; it
/// stops once nothing is underway.
class LiveController {
  /// Creates the controller.
  ///
  /// [_container] the app's providers.
  /// [_live] the live mode service.
  /// [_notifications] the system notifications, which live mode needs.
  new(this._container, this._live, this._notifications);

  final ProviderContainer _container;
  final LiveMode _live;
  final NotificationService _notifications;
  var _permitted = false;
  String? _shown;

  /// Starts following the settings, the servers and the app's visibility.
  void start() {
    _live.follow(
      onStopped: () => _container
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(liveMode: false)),
    );
    // A service that ended, also at Android's limit, shows nothing any more.
    _live.running.addListener(() {
      if (!_live.running.value) _shown = null;
    });
    final visibility = _container.read(appVisibilityProvider);
    _container
      ..listen(
        settingsProvider.select((s) => s.liveMode),
        (_, on) => unawaited(_permit(ask: on)),
      )
      ..listen(allSessionsProvider, (_, _) => _update());
    // Back in front, the user may have allowed notifications meanwhile.
    visibility.addListener(() {
      if (visibility.value) unawaited(_permit());
    });
    unawaited(_permit());
  }

  Future<void> _permit({bool ask = false}) async {
    _permitted = ask
        ? await _notifications.requestPermission()
        : await _notifications.isPermitted();
    _update();
  }

  void _update() {
    final wanted =
        _permitted &&
        _container.read(settingsProvider).liveMode &&
        _container
            .read(allSessionsProvider)
            .any(
              (session) =>
                  session.$2.attention.isNotEmpty ||
                  session.$2.items.values.any(isUnderway),
            );
    if (!wanted) {
      _shown = null;
      if (_live.running.value) unawaited(_live.stop());
      return;
    }
    if (!_live.running.value && !_container.read(appVisibilityProvider).value) {
      return;
    }
    final strings = _container.read(stringsProvider);
    final totals = _container.read(totalsProvider);
    final attention = _container.read(attentionProvider).length;
    final formats = Formats(strings.localeName, strings);
    final title = [
      strings.activeCount(totals.active),
      if (attention > 0) strings.attentionWaiting(attention),
    ].join(' · ');
    final body =
        '↓ ${formats.speed(totals.downloadRate)} · '
        '↑ ${formats.speed(totals.uploadRate)}';
    // The same text needs no new notification.
    if (_shown == '$title\n$body') return;
    _shown = '$title\n$body';
    unawaited(
      _live
          .show(
            channel: strings.liveMode,
            title: title,
            body: body,
            stop: strings.stop,
          )
          .then((started) {
            if (!started) _shown = null;
          }),
    );
  }
}
