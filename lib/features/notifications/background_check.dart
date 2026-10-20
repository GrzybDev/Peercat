import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/notifications/notice_controller.dart';
import 'package:peercat/features/sessions/session.dart';

/// Looks at the servers once while Peercat is in the background, so that
/// the notifications tell what happened, and says when to look again.
class BackgroundCheck {
  /// Creates the check.
  ///
  /// [_container] the app's providers.
  /// [_notices] what tells about the changes.
  new(this._container, this._notices);

  final ProviderContainer _container;
  final NoticeController _notices;

  // While nothing is underway, checks come hourly at most.
  static const _calm = Duration(hours: 1);

  // A server that does not answer in time is left for the next check.
  static const _wait = Duration(seconds: 45);

  /// How often to check, or null when no server has anything to tell in a
  /// notification or the user turned checks off.
  ///
  /// [settings] the app's settings.
  /// [profiles] the servers.
  static Duration? periodFor(
    AppSettings settings,
    List<ServerProfile> profiles,
  ) => profiles.any((profile) => settings.noticesOf(profile.id).isNotEmpty)
      ? settings.backgroundChecks.every
      : null;

  /// Fetches the state of each server with notifications once and tells what
  /// changed.
  ///
  /// Returns when to check again, or null for never.
  Future<Duration?> run() async {
    final settings = _container.read(settingsProvider);
    final all = _container.read(profilesProvider);
    final every = periodFor(settings, all);
    if (every == null) return null;
    final profiles = [
      for (final profile in all)
        if (settings.noticesOf(profile.id).isNotEmpty) profile,
    ];
    await Future.wait([for (final profile in profiles) _fetch(profile.id)]);
    // Brings the servers' states up to date, so the notices hear of the last
    // ones before they are told.
    _container.read(allSessionsProvider);
    await _notices.flush();
    final moving = profiles.any((profile) {
      final state = _container.read(sessionProvider(profile.id));
      return state.attention.isNotEmpty || state.items.values.any(isUnderway);
    });
    return moving || every > _calm ? every : _calm;
  }

  Future<void> _fetch(String id) async {
    final provider = sessionProvider(id);
    final state = _container.read(provider);
    // A session made just now connects by itself.
    if (state.phase == .connecting && !state.hasData) {
      final settled = Completer<void>();
      final subscription = _container.listen(provider, (_, next) {
        if (next.phase != .connecting && !settled.isCompleted) {
          settled.complete();
        }
      });
      await settled.future.timeout(_wait, onTimeout: () {});
      subscription.close();
    } else {
      await _container
          .read(provider.notifier)
          .refresh()
          .timeout(_wait, onTimeout: () {});
    }
  }
}
