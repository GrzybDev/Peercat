import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_secrets.dart';
import 'package:peercat/data/secret_store.dart';

/// A secure storage that answers after a delay, or not at all, like a Linux
/// desktop without a Secret Service.
final class _Backend implements SecretBackend {
  final values = <String, String>{};
  final writes = <String>[];
  bool available = true;

  @override
  Future<String?> read(String key) async {
    _check();
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    _check();
    // A slow first write must not be overtaken by a later one.
    await Future<void>.delayed(Duration(milliseconds: writes.isEmpty ? 20 : 0));
    writes.add('$key=$value');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _check();
    writes.add('-$key');
    values.remove(key);
  }

  void _check() {
    if (!available) {
      throw PlatformException(code: 'Libsecret error', message: 'No provider');
    }
  }
}

final _secrets = MyJDownloaderSecrets(
  email: 'user@example.com',
  loginSecret: Uint8List.fromList(List.filled(32, 1)),
  deviceSecret: Uint8List.fromList(List.filled(32, 2)),
  sessionToken: '5e55'.padRight(64, '0'),
  regainToken: 'regain',
  serverToken: Uint8List.fromList(List.filled(32, 3)),
);

void main() {
  test('keeps passwords and My.JDownloader secrets per server and writes '
      'them in the order they came', () async {
    final backend = _Backend();
    final store = SecretStore(backend);

    unawaited(store.setPassword('nas', 'first'));
    unawaited(store.setPassword('nas', 'second'));
    await store.setMyJDownloader('computer', _secrets);

    expect(await store.password('nas'), 'second');
    expect(backend.writes.take(2), [
      'server.nas.password=first',
      'server.nas.password=second',
    ]);
    final read = await store.myJDownloader('computer');
    expect(read?.sessionToken, _secrets.sessionToken);
    expect(read?.deviceToken, _secrets.deviceToken);

    await store.forget('computer');
    expect(await store.myJDownloader('computer'), isNull);
    expect(store.persistent, isTrue);
  });

  test('keeps secrets in memory for the session when the system has no '
      'secure storage', () async {
    final backend = _Backend()..available = false;
    final store = SecretStore(backend);

    await store.setPassword('nas', 'secret');

    expect(await store.password('nas'), 'secret');
    expect(store.persistent, isFalse);
    expect(backend.values, isEmpty);
  });
}
