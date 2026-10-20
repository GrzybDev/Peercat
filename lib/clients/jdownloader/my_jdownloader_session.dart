import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:meta/meta.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_transport.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_crypto.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_secrets.dart';

/// The key Peercat identifies itself with to My.JDownloader, such as
/// `Peercat/1.0.0 (Windows)`; the device sees it as the session's app.
///
/// [version] Peercat's version.
/// [os] the operating system, as `Platform.operatingSystem` names it.
String myJDownloaderAppKey({required String version, required String os}) =>
    'Peercat/$version (${_systemNames[os] ?? os})';

const _systemNames = {
  'windows': 'Windows',
  'linux': 'Linux',
  'android': 'Android',
};

/// The address of the My.JDownloader server.
final myJDownloaderServer = Uri.https('api.jdownloader.org');

/// A JDownloader in a My.JDownloader account.
final class const MyJDownloaderDevice({
  /// The device's id.
  required final String id,

  /// The name the user gave the device.
  required final String name,

  /// The kind of device, `jd` for JDownloader.
  required final String type,
}) {
  /// Creates the device.
  this;
}

/// What signing in to My.JDownloader gives: what to keep and the devices to
/// choose from.
final class const MyJDownloaderSignIn({
  /// The secrets to keep in secure storage.
  required final MyJDownloaderSecrets secrets,

  /// The devices in the account.
  required final List<MyJDownloaderDevice> devices,
}) {
  /// Creates the result.
  this;
}

/// A session with My.JDownloader that calls the devices of one account,
/// renewing itself when the server lets its token expire.
final class MyJDownloaderSession {
  /// Resumes a session from stored secrets.
  ///
  /// [secrets] the stored secrets.
  /// [appKey] the key Peercat identifies itself with, from
  /// [myJDownloaderAppKey].
  /// [onSecretsChanged] receives the secrets of each renewed session, to
  /// store them.
  /// [relay] the connection to the server, by default [myJDownloaderServer].
  new(
    MyJDownloaderSecrets secrets, {
    required this.appKey,
    this.onSecretsChanged,
    ServerHttp? relay,
  }) : _secrets = secrets,
       relay = relay ?? _relayHttp();

  /// Signs in with the account's password, which is used only here, and lists
  /// the account's devices.
  ///
  /// [email] the account's e-mail address.
  /// [password] the account's password.
  /// [appKey] the key Peercat identifies itself with, from
  /// [myJDownloaderAppKey].
  /// [keepLoginSecret] whether the secrets can sign in again without the
  /// password when the session cannot be renewed.
  /// [relay] the connection to the server, by default [myJDownloaderServer].
  static Future<MyJDownloaderSignIn> signIn({
    required String email,
    required String password,
    required String appKey,
    bool keepLoginSecret = true,
    ServerHttp? relay,
  }) async {
    final http = relay ?? _relayHttp();
    final normalizedEmail = email.trim().toLowerCase();
    final login = loginSecretOf(email, password);
    final ids = RequestIds();
    try {
      final secrets = _sessionOf(
        await _connect(http, ids, normalizedEmail, login, appKey),
        login,
        email: normalizedEmail,
        loginSecret: keepLoginSecret ? login : null,
        deviceSecret: deviceSecretOf(email, password),
      );
      return MyJDownloaderSignIn(
        secrets: secrets,
        devices: await _devices(http, ids, secrets),
      );
    } finally {
      if (relay == null) http.dio.close();
    }
  }

  /// The connection to the server.
  final ServerHttp relay;

  /// The key Peercat identifies itself with.
  final String appKey;

  /// Receives the secrets of each renewed session, to store them.
  final void Function(MyJDownloaderSecrets secrets)? onSecretsChanged;

  MyJDownloaderSecrets _secrets;
  final _ids = RequestIds();
  Future<void>? _renewal;

  /// The current secrets.
  MyJDownloaderSecrets get secrets => _secrets;

  /// The app key the server holds for this session, in lower case as the
  /// server keeps it, which the device sees.
  @visibleForTesting
  Future<String?> appKeyOnServer() => _withSession((secrets) async {
    final json = await _callServer(relay, _ids, '/my/getsessioninfo', {
      'sessiontoken': secrets.sessionToken,
      'queryToken': secrets.sessionToken,
    }, secrets.serverToken);
    return json['appKey'] as String?;
  });

  /// Calls a method of a device, encrypted end to end with the device's key.
  ///
  /// [http] the relay or a direct connection to the device.
  /// [deviceId] the device's id.
  /// [path] the namespace and method, such as `/device/ping`.
  /// [params] the method's parameters in their order.
  /// [timeout] how long to wait for the answer, when not the usual time.
  /// [cancelToken] cancels the call.
  ///
  /// Returns the method's result. Throws a [ClientFailure], or a [JdError]
  /// for an error the device reported.
  Future<Object?> callDevice(
    ServerHttp http,
    String deviceId,
    String path,
    List<Object?> params, {
    Duration? timeout,
    CancelToken? cancelToken,
  }) => _withSession((secrets) async {
    final id = _ids.next();
    final key = secrets.deviceToken;
    final request = jsonEncode({
      'url': path,
      'params': [for (final param in params) jsonEncode(param)],
      'rid': id,
      'apiVer': 1,
    });
    final response = await _post(
      http,
      '/t_${secrets.sessionToken}_$deviceId$path',
      readOnly: readsOnly(path),
      data: encryptPayload(key, request),
      contentType: 'application/aesjson-jd; charset=utf-8',
      timeout: timeout,
      cancelToken: cancelToken,
    );
    final body = response.data ?? '';
    if (response.statusCode != HttpStatus.ok) {
      throw _failureOf(response, jsonObjectOf(body) ?? _decrypted(key, body));
    }
    return _answerTo(id, _decrypted(key, body))['data'];
  });

  Future<T> _withSession<T>(
    Future<T> Function(MyJDownloaderSecrets secrets) call,
  ) async {
    final secrets = _secrets;
    try {
      return await call(secrets);
    } on _TokenInvalid {
      await _renew(secrets);
    }
    try {
      return await call(_secrets);
    } on _TokenInvalid {
      throw const Unauthorized();
    }
  }

  Future<void> _renew(MyJDownloaderSecrets stale) {
    if (!identical(stale, _secrets)) return Future.value();
    return _renewal ??= _reconnect(stale).whenComplete(() => _renewal = null);
  }

  Future<void> _reconnect(MyJDownloaderSecrets old) async {
    final secrets = await _reconnected(old) ?? await _signedInAgain(old);
    _secrets = secrets;
    onSecretsChanged?.call(secrets);
  }

  Future<MyJDownloaderSecrets?> _reconnected(MyJDownloaderSecrets old) async {
    try {
      final json = await _callServer(relay, _ids, '/my/reconnect', {
        'appkey': appKey,
        'sessiontoken': old.sessionToken,
        'regaintoken': old.regainToken,
      }, old.serverToken);
      // The new server token chains from the old one, not from the secret.
      return _renewedOf(json, old.serverToken, old);
    } on _TokenInvalid {
      return null;
    } on Unauthorized {
      return null;
    }
  }

  Future<MyJDownloaderSecrets> _signedInAgain(MyJDownloaderSecrets old) async {
    final login = old.loginSecret;
    if (login == null) throw const Unauthorized();
    try {
      return _renewedOf(
        await _connect(relay, _ids, old.email, login, appKey),
        login,
        old,
      );
    } on _TokenInvalid {
      throw const Unauthorized();
    }
  }

  static Future<List<MyJDownloaderDevice>> _devices(
    ServerHttp http,
    RequestIds ids,
    MyJDownloaderSecrets secrets,
  ) async {
    final json = await _callServer(http, ids, '/my/listdevices', {
      'sessiontoken': secrets.sessionToken,
    }, secrets.serverToken);
    return [
      if (json['list'] case final List<Object?> devices)
        for (final device in devices)
          if (device case {
            'id': final String id,
            'name': final String name,
            'type': final String type,
          })
            MyJDownloaderDevice(id: id, name: name, type: type),
    ];
  }

  static Future<Map<String, Object?>> _connect(
    ServerHttp http,
    RequestIds ids,
    String email,
    Uint8List loginSecret,
    String appKey,
  ) => _callServer(http, ids, '/my/connect', {
    'email': email,
    'appkey': appKey,
  }, loginSecret);

  static MyJDownloaderSecrets _renewedOf(
    Map<String, Object?> json,
    Uint8List base,
    MyJDownloaderSecrets old,
  ) => _sessionOf(
    json,
    base,
    email: old.email,
    loginSecret: old.loginSecret,
    deviceSecret: old.deviceSecret,
  );

  static MyJDownloaderSecrets _sessionOf(
    Map<String, Object?> json,
    Uint8List base, {
    required String email,
    required Uint8List? loginSecret,
    required Uint8List deviceSecret,
  }) {
    if (json case {
      'sessiontoken': final String session,
      'regaintoken': final String regain,
    }) {
      return MyJDownloaderSecrets(
        email: email,
        loginSecret: loginSecret,
        deviceSecret: deviceSecret,
        sessionToken: session,
        regainToken: regain,
        serverToken: sessionKeyOf(base, session),
      );
    }
    throw const ProtocolError('No session in the answer');
  }

  static Future<Map<String, Object?>> _callServer(
    ServerHttp http,
    RequestIds ids,
    String path,
    Map<String, String> query,
    Uint8List key,
  ) async {
    final id = ids.next();
    final pairs = [
      // A space goes as %20: not every decoder reads form encoding's `+` as
      // one, and the app key has spaces.
      for (final MapEntry(key: name, :value) in query.entries)
        '$name=${Uri.encodeComponent(value)}',
      'rid=$id',
    ];
    final pathAndQuery = '$path?${pairs.join('&')}';
    final response = await _post(
      http,
      '$pathAndQuery&signature=${signatureOf(key, pathAndQuery)}',
    );
    final body = response.data ?? '';
    if (response.statusCode != HttpStatus.ok) {
      // JdError stands for what a device reports, not the server.
      throw switch (_failureOf(response, jsonObjectOf(body))) {
        final JdError error => ServerError('$error'),
        final failure => failure,
      };
    }
    return _answerTo(id, _decrypted(key, body));
  }

  static Future<Response<String>> _post(
    ServerHttp http,
    String path, {
    bool readOnly = false,
    String? data,
    String? contentType,
    Duration? timeout,
    CancelToken? cancelToken,
  }) async {
    try {
      return await http.post(
        path,
        readOnly: readOnly,
        data: data,
        cancelToken: cancelToken,
        options: Options(
          contentType: contentType,
          responseType: .plain,
          receiveTimeout: timeout,
          validateStatus: (_) => true,
        ),
      );
    } on DioException catch (error) {
      throw http.failureOf(error);
    }
  }

  static Exception _failureOf(
    Response<String> response,
    Map<String, Object?>? error,
  ) {
    final status = response.statusCode;
    final type = error?['type'];
    if (type == 'TOKEN_INVALID' || status == 407) return const _TokenInvalid();
    return switch (type) {
      'AUTH_FAILED' || 'EMAIL_INVALID' => const Unauthorized(),
      'OFFLINE' => const Unreachable('The device is offline'),
      'TOO_MANY_REQUESTS' || 'OVERLOAD' || 'MAINTENANCE' => RateLimited(
        retryAfter: ServerHttp.retryAfterOf(response),
      ),
      final String other => JdError(other, error?['data']),
      _ => switch (status) {
        HttpStatus.forbidden => const Unauthorized(),
        HttpStatus.tooManyRequests ||
        HttpStatus.badGateway ||
        HttpStatus.serviceUnavailable => RateLimited(
          retryAfter: ServerHttp.retryAfterOf(response),
        ),
        _ => ProtocolError('HTTP $status without an error'),
      },
    };
  }

  static Map<String, Object?> _answerTo(int id, Map<String, Object?>? json) {
    if (json == null) throw const ProtocolError('Not a JSON object');
    if (json['rid'] != id) throw const ProtocolError('Answer to another call');
    return json;
  }

  static Map<String, Object?>? _decrypted(Uint8List key, String body) {
    try {
      return jsonObjectOf(decryptPayload(key, body));
    } on FormatException {
      return null;
    }
  }

  // Two sockets carry a poll's calls without opening more on every tick.
  static ServerHttp _relayHttp() => ServerHttp(
    baseUri: myJDownloaderServer,
    timeout: const Duration(seconds: 20),
    idleTimeout: jdIdleTimeout,
    maxConnections: 2,
  );
}

final class _TokenInvalid implements Exception {
  const new();
}
