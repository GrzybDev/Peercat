// The dbus package's own bus serves clients on Linux only.
@TestOn('linux')
library;

import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/platform/desktop/linux_tray_host.dart';

const _watcherName = 'org.kde.StatusNotifierWatcher';

class _Watcher extends DBusObject {
  new() : super(DBusObjectPath('/StatusNotifierWatcher'));

  bool hosted = true;

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async {
    if (interface == _watcherName && name == 'IsStatusNotifierHostRegistered') {
      return DBusGetPropertyResponse(DBusBoolean(hosted));
    }
    return DBusMethodErrorResponse.unknownProperty();
  }
}

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late DBusServer server;
  late DBusAddress address;

  setUp(() async {
    server = DBusServer();
    address = await server.listenAddress(
      DBusAddress.unix(dir: Directory.systemTemp),
    );
  });

  tearDown(() => server.close());

  Future<(DBusClient, _Watcher)> startWatcher({required bool hosted}) async {
    final client = DBusClient(address);
    final watcher = _Watcher()..hosted = hosted;
    await client.registerObject(watcher);
    await client.requestName(_watcherName);
    return (client, watcher);
  }

  test('a session without a watcher has no tray', () async {
    final host = LinuxTrayHost(DBusClient(address));
    addTearDown(host.dispose);

    await host.start(onWatcher: () {});

    expect(host.available.value, isFalse);
  });

  test(
    'follows a watcher that comes late, its hosts, and its leaving',
    () async {
      final host = LinuxTrayHost(DBusClient(address));
      addTearDown(host.dispose);
      var watchers = 0;
      await host.start(onWatcher: () => watchers++);

      final (client, watcher) = await startWatcher(hosted: true);
      await _until(() => host.available.value);
      expect(watchers, 1);

      watcher.hosted = false;
      await watcher.emitSignal(_watcherName, 'StatusNotifierHostUnregistered');
      await _until(() => !host.available.value);

      watcher.hosted = true;
      await watcher.emitSignal(_watcherName, 'StatusNotifierHostRegistered');
      await _until(() => host.available.value);

      await client.close();
      await _until(() => !host.available.value);
      expect(watchers, 1);
    },
  );

  test('a watcher without a host shows no tray', () async {
    final (client, _) = await startWatcher(hosted: false);
    addTearDown(client.close);
    final host = LinuxTrayHost(DBusClient(address));
    addTearDown(host.dispose);

    await host.start(onWatcher: () {});

    expect(host.available.value, isFalse);
  });
}
