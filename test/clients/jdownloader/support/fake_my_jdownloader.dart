import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_crypto.dart';

import '../../http/connection_failures.dart';

/// An error the fake device answers a call with.
final class FakeDeviceError implements Exception {
  /// Creates the error.
  ///
  /// [status] the HTTP status of the answer.
  /// [type] JDownloader's name of the error.
  new(this.status, this.type);

  /// The HTTP status of the answer.
  final int status;

  /// JDownloader's name of the error.
  final String type;
}

/// Plays My.JDownloader and one device behind it, checking every signature
/// and encryption the way the real server and JDownloader do.
final class FakeMyJDownloader implements HttpClientAdapter {
  /// Creates the relay with one account and its device.
  ///
  /// [email] the account's e-mail address.
  /// [password] the account's password.
  /// [deviceId] the device's id.
  /// [device] answers the device's methods; every call answers true without
  /// it.
  new({
    required String email,
    required String password,
    this.deviceId = 'dev0123456789abcdef0123456789abcd',
    Object? Function(String path, List<Object?> params)? device,
  }) : _email = email.trim().toLowerCase(),
       _loginSecret = loginSecretOf(email, password),
       _deviceSecret = deviceSecretOf(email, password),
       device = device ?? ((_, _) => true);

  /// The id of the account's device; a call to any other finds it offline.
  final String deviceId;

  /// The ids of more devices in the account, of the same name.
  final namesakes = <String>[];
  final String _email;
  final Uint8List _loginSecret;
  final Uint8List _deviceSecret;

  /// Answers the device's methods; throws [FakeDeviceError] for errors.
  Object? Function(String path, List<Object?> params) device;

  /// Every path called, with `/my/` server calls and `/t_` device calls.
  final calls = <String>[];

  /// Every server call's path and query as sent, signature included.
  final queries = <String>[];

  /// The app key of the current session, as the server decoded it.
  String? appKey;

  /// The origin of every call, to tell the relay from direct connections.
  final origins = <String>[];

  /// The device calls decrypted, as JDownloader sees them.
  final deviceRequests = <Map<String, Object?>>[];

  /// The current session token.
  String? session;
  String? _regain;
  late Uint8List _serverToken;
  var _issued = 0;

  /// Makes the next calls fail with TOKEN_INVALID until a reconnect.
  bool sessionExpired = false;

  /// Makes reconnects fail too, as when the regain token expired.
  bool regainExpired = false;

  /// Answers the next device call with a bare 407.
  bool answer407 = false;

  /// Answers every call with this server error type and status.
  (int, String)? serverError;

  /// How many of the next calls find their connection closed by the
  /// server, which never sees them.
  int closedConnections = 0;

  /// Creates a connection to this fake.
  ///
  /// [base] the address the connection believes it reaches.
  ServerHttp http([String base = 'https://api.jdownloader.org']) =>
      ServerHttp(baseUri: Uri.parse(base))..dio.httpClientAdapter = this;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (closedConnections > 0) {
      closedConnections--;
      throw closedConnection(options);
    }
    final uri = options.uri;
    calls.add(uri.path);
    origins.add(uri.origin);
    if (serverError case (final status, final type)) {
      return _plain(status, {'src': 'MYJD', 'type': type});
    }
    if (uri.path.startsWith('/my/')) return _server(uri);
    return _device(uri, options.data! as String);
  }

  @override
  void close({bool force = false}) {}

  ResponseBody _server(Uri uri) {
    final query = uri.query;
    queries.add('${uri.path}?$query');
    final signed = query.substring(0, query.lastIndexOf('&signature='));
    final params = uri.queryParameters;
    final rid = int.parse(params['rid']!);
    final Uint8List key;
    switch (uri.path) {
      case '/my/connect':
        key = _loginSecret;
        if (params['email'] != _email) return _error(403, 'AUTH_FAILED');
      case '/my/reconnect':
        key = _serverToken;
        if (regainExpired || params['regaintoken'] != _regain) {
          return _error(403, 'TOKEN_INVALID');
        }
      default:
        key = _serverToken;
        if (sessionExpired || params['sessiontoken'] != session) {
          return _error(403, 'TOKEN_INVALID');
        }
    }
    if (signatureOf(key, '${uri.path}?$signed') != params['signature']) {
      return _error(400, 'BAD_REQUEST');
    }
    final answer = <String, Object?>{'rid': rid};
    switch (uri.path) {
      case '/my/connect' || '/my/reconnect':
        final previous = uri.path == '/my/connect'
            ? _loginSecret
            : _serverToken;
        appKey = params['appkey'];
        session = (++_issued).toRadixString(16).padLeft(40, '0');
        _regain = 'feed${_issued.toRadixString(16).padLeft(36, '0')}';
        _serverToken = sessionKeyOf(previous, session!);
        sessionExpired = false;
        answer
          ..['sessiontoken'] = session
          ..['regaintoken'] = _regain;
      case '/my/getsessioninfo':
        // The relay keeps app keys in lower case.
        answer
          ..['sessionToken'] = params['queryToken']
          ..['appKey'] = appKey?.toLowerCase();
      case '/my/listdevices':
        answer['list'] = [
          for (final id in [deviceId, ...namesakes])
            {'id': id, 'type': 'jd', 'name': 'JDownloader@desk'},
        ];
    }
    return ResponseBody.fromString(
      encryptPayload(key, jsonEncode(answer)),
      200,
    );
  }

  ResponseBody _device(Uri uri, String body) {
    final prefix = '/t_${session}_$deviceId';
    if (answer407) {
      answer407 = false;
      return ResponseBody.fromString('', 407);
    }
    if (sessionExpired || !uri.path.startsWith('/t_${session}_')) {
      return _error(403, 'TOKEN_INVALID');
    }
    if (!uri.path.startsWith(prefix)) return _error(504, 'OFFLINE');
    final key = sessionKeyOf(_deviceSecret, session!);
    final request =
        jsonDecode(decryptPayload(key, body)) as Map<String, Object?>;
    deviceRequests.add(request);
    final path = uri.path.substring(prefix.length);
    if (request['url'] != path) return _error(400, 'BAD_REQUEST');
    final params = [
      for (final param in request['params']! as List)
        jsonDecode(param as String),
    ];
    try {
      final data = device(path, params);
      return ResponseBody.fromString(
        encryptPayload(key, jsonEncode({'rid': request['rid'], 'data': data})),
        200,
      );
    } on FakeDeviceError catch (error) {
      return ResponseBody.fromString(
        encryptPayload(
          key,
          jsonEncode({'src': 'DEVICE', 'type': error.type, 'data': null}),
        ),
        error.status,
      );
    }
  }

  static ResponseBody _error(int status, String type) =>
      _plain(status, {'src': 'MYJD', 'type': type});

  static ResponseBody _plain(int status, Map<String, Object?> json) =>
      ResponseBody.fromString(
        jsonEncode(json),
        status,
        headers: {
          'retry-after': ['30'],
        },
      );
}
