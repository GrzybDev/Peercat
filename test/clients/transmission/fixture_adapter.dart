import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../http/connection_failures.dart';

/// Replays HTTP exchanges recorded from a real Transmission daemon and fails
/// the test unless the client sends exactly the recorded requests.
///
/// A fixture is a JSON list of `{request: {session_id, body}, response:
/// {status, headers, body}}` with JSON bodies stored decoded.
final class FixtureAdapter implements HttpClientAdapter {
  /// Creates an adapter that replays [exchanges].
  new(this.exchanges);

  /// Loads `test/fixtures/transmission/<name>.json`.
  ///
  /// [name] the fixture's path under that folder, without the extension.
  factory load(String name) => FixtureAdapter(
    (jsonDecode(
      File('test/fixtures/transmission/$name.json').readAsStringSync(),
    ) as List).cast<Map<String, Object?>>(),
  );

  /// The recorded exchanges, in the order the client must send them.
  final List<Map<String, Object?>> exchanges;

  /// The decoded bodies of the requests sent so far.
  final requests = <Object?>[];

  /// Ports where connecting fails as if nothing listened there.
  final deadPorts = <int>{};

  /// Failures that the next requests meet instead of the recording, which
  /// keeps its place for the requests after them.
  final failures = <DioException Function(RequestOptions options)>[];

  /// Whether every recorded request was sent.
  bool get finished => requests.length == exchanges.length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (deadPorts.contains(options.uri.port)) throw refusedConnection(options);
    if (failures.isNotEmpty) throw failures.removeAt(0)(options);
    final builder = BytesBuilder(copy: false);
    await requestStream?.forEach(builder.add);
    final body = jsonDecode(utf8.decode(builder.takeBytes()));
    final index = requests.length;
    expect(index, lessThan(exchanges.length), reason: 'Unexpected $body');
    final request = exchanges[index]['request']! as Map<String, Object?>;
    expect(body, request['body'], reason: 'Request $index');
    expect(
      options.headers['X-Transmission-Session-Id'],
      request['session_id'],
      reason: 'Session id of request $index',
    );
    requests.add(body);
    final response = exchanges[index]['response']! as Map<String, Object?>;
    final responseBody = response['body'];
    return ResponseBody.fromString(
      responseBody is String ? responseBody : jsonEncode(responseBody),
      response['status']! as int,
      headers: {
        for (final MapEntry(:key, :value)
            in (response['headers']! as Map<String, Object?>).entries)
          key: ['$value'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
