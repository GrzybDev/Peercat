import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

/// Whether a Linux desktop shows tray icons: a StatusNotifierWatcher on the
/// session bus with a host registered, as on KDE, Xfce, Cinnamon and GNOME
/// with the AppIndicator extension; vanilla GNOME has none.
class LinuxTrayHost {
  /// Creates the watcher.
  ///
  /// [bus] the session bus; a client of its own by default.
  new([DBusClient? bus]) : _bus = bus ?? DBusClient.session();

  static const _watcher = 'org.kde.StatusNotifierWatcher';
  static final _path = DBusObjectPath('/StatusNotifierWatcher');

  final DBusClient _bus;
  final _subscriptions = <StreamSubscription<void>>[];

  /// Whether a tray shows Peercat's icon; false until the bus answers.
  final ValueNotifier<bool> available = ValueNotifier(false);

  /// Asks the bus once and follows watchers and hosts as they come and go.
  ///
  /// [onWatcher] called when a watcher appears after the start, such as
  /// after the panel restarts; an icon registers with a watcher only when
  /// it is created.
  Future<void> start({required VoidCallback onWatcher}) async {
    _subscriptions
      ..add(
        _bus.nameOwnerChanged.listen((event) {
          if (event.name != _watcher) return;
          if (event.newOwner != null) onWatcher();
          unawaited(_check());
        }),
      )
      ..add(
        DBusSignalStream(
          _bus,
          interface: _watcher,
          name: 'StatusNotifierHostRegistered',
          path: _path,
        ).listen((_) => available.value = true),
      )
      ..add(
        DBusSignalStream(
          _bus,
          interface: _watcher,
          name: 'StatusNotifierHostUnregistered',
          path: _path,
        ).listen((_) => unawaited(_check())),
      );
    await _check();
  }

  Future<void> _check() async {
    try {
      final hosted = await DBusRemoteObject(
        _bus,
        name: _watcher,
        path: _path,
      ).getProperty(_watcher, 'IsStatusNotifierHostRegistered');
      available.value = hosted.asBoolean();
    } on Exception {
      // No watcher, or no session bus at all.
      available.value = false;
    }
  }

  /// Stops following the bus.
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _bus.close();
  }
}
