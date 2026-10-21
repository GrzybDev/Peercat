import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/transmission/rpc_names.dart';

/// The two message formats of Transmission's RPC.
enum _Dialect {
  /// The original format with `arguments` and `tag` and mixed names, the
  /// only one before Transmission 4.1.
  legacy,

  /// JSON-RPC 2.0 with snake_case names, since Transmission 4.1.
  jsonRpc,
}

/// One method call with its parameters, both in snake_case.
typedef RpcCall = (String method, Map<String, Object?> params);

/// Talks to one Transmission daemon in the dialect it speaks.
///
/// Callers use snake_case names only; for the legacy dialect they are
/// translated both ways.
final class TransmissionRpc {
  /// Creates the connection; [negotiate] must succeed before other calls.
  ///
  /// [_http] the HTTP connection to the daemon's RPC address.
  new(this._http);

  static const _sessionHeader = 'X-Transmission-Session-Id';
  static const _versionHeader = 'X-Transmission-Rpc-Version';
  static const _reads = {
    'session_get',
    'session_stats',
    'torrent_get',
    'free_space',
  };

  final ServerHttp _http;
  _Dialect? _dialect;
  String? _sessionId;
  int _lastTag = 0;
  int _handshakes = 0;

  /// How often the daemon handed out a new session id; a change between
  /// polls may mean it restarted.
  int get handshakes => _handshakes;

  /// Whether the daemon speaks JSON-RPC 2.0 rather than the legacy dialect.
  bool get jsonRpc => _active == .jsonRpc;

  /// Detects the dialect and reads the daemon's session settings.
  ///
  /// [fields] the snake_case session fields to read; the result always
  /// holds the version fields too.
  Future<Map<String, Object?>> negotiate(List<String> fields) async {
    _dialect = null;
    _sessionId = null;
    final call = (
      'session_get',
      {
        'fields': ['version', 'rpc_version', 'rpc_version_semver', ...fields],
      },
    );
    final probeTag = ++_lastTag;
    var response = await _post(
      () => _envelope(call, probeTag),
      readOnly: _readOnly([call]),
    );
    if (_dialect == null) {
      // No 409 came, as behind a proxy that keeps its own session id; only
      // a JSON-RPC server answers the probe in kind.
      final isJsonRpc = response is Map && response.containsKey('jsonrpc');
      _dialect = isJsonRpc ? .jsonRpc : .legacy;
      if (!isJsonRpc) {
        final tag = ++_lastTag;
        response = await _post(
          () => _envelope(call, tag),
          readOnly: _readOnly([call]),
        );
      }
    }
    final session = _result(response, call.$1);
    // Servers that speak JSON-RPC but omit the header (4.1.0 beta 4, or a
    // proxy that drops it) still report their semantic version.
    if (_majorOf(session['rpc_version_semver']) >= 6) _dialect = .jsonRpc;
    return session;
  }

  /// Calls one method.
  ///
  /// [method] the snake_case method name.
  /// [params] the snake_case parameters.
  /// [timeout] how long to wait for the answer of a method that takes
  /// longer than the connection's own limit.
  Future<Map<String, Object?>> send(
    String method, [
    Map<String, Object?> params = const {},
    Duration? timeout,
  ]) async => (await sendAll([(method, params)], timeout: timeout)).single;

  /// Calls several methods, in one HTTP request when the dialect allows.
  ///
  /// [calls] the calls, at least one; the results come in the same order.
  /// [optional] the positions of calls whose refusal by the daemon gives an
  /// empty result instead of failing them all.
  /// [timeout] how long to wait for the answer, when longer than the
  /// connection's own limit.
  Future<List<Map<String, Object?>>> sendAll(
    List<RpcCall> calls, {
    Set<int> optional = const {},
    Duration? timeout,
  }) async {
    final tags = [for (final _ in calls) ++_lastTag];
    Map<String, Object?> result(int index, Object? response) {
      try {
        return _result(response, calls[index].$1);
      } on ServerError {
        if (!optional.contains(index)) rethrow;
        return const {};
      }
    }

    if (_active == .legacy || calls.length == 1) {
      return [
        for (final (index, call) in calls.indexed)
          result(
            index,
            await _post(
              () => _envelope(call, tags[index]),
              readOnly: _readOnly([call]),
              timeout: timeout,
            ),
          ),
      ];
    }
    final response = await _post(
      () => [
        for (final (index, call) in calls.indexed) _envelope(call, tags[index]),
      ],
      readOnly: _readOnly(calls),
      timeout: timeout,
    );
    if (response is! List) throw const ProtocolError('Batch without a list');
    final byTag = {
      for (final item in response)
        if (item is Map) item['id']: item,
    };
    return [
      for (final (index, _) in calls.indexed) result(index, byTag[tags[index]]),
    ];
  }

  /// Closes the HTTP connection.
  void close() => _http.dio.close(force: true);

  // The probe goes out as JSON-RPC until the daemon shows its dialect.
  _Dialect get _active => _dialect ?? .jsonRpc;

  Object _envelope(RpcCall call, int tag) {
    final (method, params) = call;
    if (_active == .jsonRpc) {
      return {'jsonrpc': '2.0', 'method': method, 'params': params, 'id': tag};
    }
    return {
      'method': legacyName(method, method),
      'arguments': {
        for (final MapEntry(:key, :value) in params.entries)
          legacyName(method, key): switch (key) {
            'fields' => [
              for (final field in value! as List<String>)
                legacyName(method, field),
            ],
            'ids' when value == 'recently_active' => legacyName(
              method,
              'recently_active',
            ),
            _ => value,
          },
      },
      'tag': tag,
    };
  }

  Map<String, Object?> _result(Object? response, String method) {
    if (response is! Map<String, Object?>) {
      throw ProtocolError('No answer to $method');
    }
    if (_active == .jsonRpc) {
      final error = response['error'];
      if (error is Map) {
        final data = error['data'];
        final detail = data is Map ? data['error_string'] : null;
        throw ServerError('${detail ?? error['message']}');
      }
      final result = response['result'];
      return result is Map<String, Object?> ? result : const {};
    }
    final translated = _snakeCase(response['arguments']);
    final arguments = translated is Map<String, Object?>
        ? translated
        : const <String, Object?>{};
    // 4.0.0 to 4.0.2 report a duplicate add as an error string, with the
    // existing torrent in the arguments.
    if (response['result'] != 'success' &&
        !arguments.containsKey('torrent_duplicate')) {
      throw ServerError('${response['result']}');
    }
    return arguments;
  }

  Future<Object?> _post(
    Object Function() body, {
    required bool readOnly,
    Duration? timeout,
  }) async {
    for (var attempt = 0; ; attempt++) {
      try {
        final response = await _http.post(
          '',
          readOnly: readOnly,
          data: jsonEncode(body()),
          options: Options(
            responseType: .plain,
            contentType: Headers.jsonContentType,
            receiveTimeout: timeout,
            headers: {if (_sessionId != null) _sessionHeader: _sessionId},
          ),
        );
        return _decode(response.data);
      } on DioException catch (error) {
        final response = error.response;
        if (response?.statusCode == 409 && attempt == 0) {
          _acceptSession(response!.headers);
          continue;
        }
        throw _failureOf(error);
      }
    }
  }

  void _acceptSession(Headers headers) {
    final id = headers.value(_sessionHeader);
    if (id == null) {
      throw const ProtocolError('409 without a session id');
    }
    _sessionId = id;
    _handshakes++;
    _dialect ??= _majorOf(headers.value(_versionHeader)) >= 6
        ? .jsonRpc
        : .legacy;
  }

  ClientFailure _failureOf(DioException error) {
    final response = error.response;
    final text = _plainText(response?.data);
    return switch (response?.statusCode) {
      409 => const ProtocolError('The session id was refused'),
      // The host whitelist and, in 3.00, the IP whitelist explain
      // themselves; 4.x answers both an IP refusal and a lockout with a
      // bare 403, which says nothing more than a refused login.
      421 => ServerError(text),
      403 when text != '403: Forbidden' && text.isNotEmpty => ServerError(text),
      _ => _http.failureOf(error),
    };
  }

  static Object? _decode(String? body) {
    try {
      return jsonDecode(body ?? '');
    } on FormatException {
      throw const ProtocolError('Not a Transmission RPC answer');
    }
  }

  static Object? _snakeCase(Object? value) => switch (value) {
    Map() => {
      for (final MapEntry(:key, :value) in value.entries)
        snakeName('$key'): key == 'torrents'
            ? _snakeTable(value)
            : _snakeCase(value),
    },
    List() => [for (final item in value) _snakeCase(item)],
    _ => value,
  };

  // In table format the first row names the fields.
  static Object? _snakeTable(Object? torrents) {
    if (torrents is! List || torrents.isEmpty || torrents.first is! List) {
      return _snakeCase(torrents);
    }
    return [
      [for (final name in torrents.first as List) snakeName('$name')],
      for (final row in torrents.skip(1)) _snakeCase(row),
    ];
  }

  static int _majorOf(Object? version) =>
      int.tryParse('$version'.split('.').first) ?? 0;

  static bool _readOnly(List<RpcCall> calls) =>
      calls.every((call) => _reads.contains(call.$1));

  static String _plainText(Object? body) => '${body ?? ''}'
      .replaceAll(RegExp('<[^>]*>'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
