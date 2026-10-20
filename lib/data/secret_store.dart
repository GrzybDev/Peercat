import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_secrets.dart';

/// Where secrets are written.
abstract interface class SecretBackend {
  /// Reads a value, or returns null when there is none.
  ///
  /// [key] the value's key.
  Future<String?> read(String key);

  /// Writes a value.
  ///
  /// [key] the value's key.
  /// [value] the value.
  Future<void> write(String key, String value);

  /// Removes a value.
  ///
  /// [key] the value's key.
  Future<void> delete(String key);
}

/// The system's secure storage: the Keystore on Android, files encrypted for
/// the user on Windows and the Secret Service on Linux.
final class SystemSecretBackend implements SecretBackend {
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Keeps the passwords and My.JDownloader secrets of server profiles.
///
/// Calls run one after another, as concurrent writes can lose data in the
/// Windows storage. Where the system offers no secure storage, as on a Linux
/// desktop without a Secret Service, secrets stay in memory until Peercat
/// ends and [persistent] turns false.
class SecretStore {
  /// Creates the store.
  ///
  /// [_backend] where the secrets are written.
  new(this._backend);

  final SecretBackend _backend;
  final _memory = <String, String>{};
  Future<void> _queue = Future.value();
  bool _persistent = true;

  /// Whether secrets survive a restart of Peercat.
  bool get persistent => _persistent;

  /// The password of a server, if one is kept.
  ///
  /// [profileId] the server profile's id.
  Future<String?> password(String profileId) => _read(_passwordKey(profileId));

  /// Keeps the password of a server, or forgets it when null.
  ///
  /// [profileId] the server profile's id.
  /// [password] the password.
  Future<void> setPassword(String profileId, String? password) =>
      _write(_passwordKey(profileId), password);

  /// The My.JDownloader secrets of a server, if any are kept.
  ///
  /// [profileId] the server profile's id.
  Future<MyJDownloaderSecrets?> myJDownloader(String profileId) async {
    final stored = await _read(_myJDownloaderKey(profileId));
    if (stored == null) return null;
    try {
      return MyJDownloaderSecrets.fromJson(
        jsonDecode(stored) as Map<String, Object?>,
      );
    } on Object {
      // Unreadable secrets only mean signing in again.
      return null;
    }
  }

  /// Keeps the My.JDownloader secrets of a server, or forgets them when null.
  ///
  /// [profileId] the server profile's id.
  /// [secrets] the secrets.
  Future<void> setMyJDownloader(
    String profileId,
    MyJDownloaderSecrets? secrets,
  ) => _write(
    _myJDownloaderKey(profileId),
    secrets == null ? null : jsonEncode(secrets.toJson()),
  );

  /// Forgets every secret of a server.
  ///
  /// [profileId] the server profile's id.
  Future<void> forget(String profileId) async {
    await setPassword(profileId, null);
    await setMyJDownloader(profileId, null);
  }

  Future<String?> _read(String key) => _serial(() async {
    if (!_persistent) return _memory[key];
    try {
      return await _backend.read(key);
    } on PlatformException {
      _persistent = false;
      return _memory[key];
    }
  });

  Future<void> _write(String key, String? value) => _serial(() async {
    if (value == null) {
      _memory.remove(key);
    } else {
      _memory[key] = value;
    }
    if (!_persistent) return;
    try {
      await (value == null ? _backend.delete(key) : _backend.write(key, value));
    } on PlatformException {
      _persistent = false;
    }
  });

  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _queue.then((_) => operation());
    _queue = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  static String _passwordKey(String profileId) => 'server.$profileId.password';

  static String _myJDownloaderKey(String profileId) =>
      'server.$profileId.myjdownloader';
}

/// The secrets of the server profiles.
final secretStoreProvider = Provider<SecretStore>(
  (ref) => SecretStore(SystemSecretBackend()),
);
