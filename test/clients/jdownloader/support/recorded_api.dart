import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import '../../http/connection_failures.dart';

/// One call to JDownloader's local API with the answer it got.
final class Exchange {
  /// Creates the exchange.
  ///
  /// [path] the method called.
  /// [params] its parameters.
  /// [status] the HTTP status of the answer.
  /// [body] the answer's body.
  new({
    required this.path,
    required this.params,
    required this.status,
    required this.body,
  });

  /// Reads an exchange as [toJson] writes it.
  ///
  /// [json] the exchange from a scenario file.
  factory fromJson(Map<String, Object?> json) => Exchange(
    path: json['path']! as String,
    params: json['params']! as List<Object?>,
    status: json['status']! as int,
    body: json.containsKey('response')
        ? jsonEncode(json['response'])
        : json['text']! as String,
  );

  /// The method called.
  final String path;

  /// The parameters of the call.
  final List<Object?> params;

  /// The HTTP status of the answer.
  final int status;

  /// The answer's body.
  final String body;

  /// The exchange for a scenario file, with a JSON answer stored decoded.
  Map<String, Object?> toJson() {
    Object? response;
    try {
      response = jsonDecode(body);
    } on FormatException {
      return {'path': path, 'params': params, 'status': status, 'text': body};
    }
    return {
      'path': path,
      'params': params,
      'status': status,
      'response': response,
    };
  }
}

/// The calls a client sent, in their order.
typedef Calls = List<({String path, List<Object?> params})>;

({String path, List<Object?> params}) _callOf(RequestOptions options) {
  final request = jsonDecode(options.data! as String) as Map<String, Object?>;
  return (
    path: request['url']! as String,
    params: request['params']! as List<Object?>,
  );
}

/// Answers calls with the exchanges recorded from a real JDownloader.
///
/// A call that was not recorded with the same parameters gets a 599 answer
/// and is kept in [unexpected], so a test can tell the client changed what
/// it asks.
final class ReplayAdapter implements HttpClientAdapter {
  /// Creates an adapter that answers with the given exchanges.
  new(this._exchanges);

  /// Loads the exchanges of a recorded scenario.
  ///
  /// [name] the scenario's name.
  factory scenario(String name) => ReplayAdapter([
    for (final json
        in jsonDecode(File(fixturePath(name)).readAsStringSync()) as List)
      Exchange.fromJson(json as Map<String, Object?>),
  ]);

  final List<Exchange> _exchanges;
  final _used = <Exchange>{};

  /// Every call, in its order.
  final Calls calls = [];

  /// The calls without a recording.
  final Calls unexpected = [];

  /// How many of the next calls find their connection closed by the
  /// server, which never sees them.
  int closedConnections = 0;

  /// The recorded exchanges no call has used yet.
  Iterable<Exchange> get unused => _exchanges.whereNot(_used.contains);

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
    final call = _callOf(options);
    calls.add(call);
    final exchange = _exchanges.firstWhereOrNull(
      (exchange) =>
          !_used.contains(exchange) &&
          exchange.path == call.path &&
          const DeepCollectionEquality().equals(exchange.params, call.params),
    );
    if (exchange == null) {
      unexpected.add(call);
      return ResponseBody.fromString('No recording', 599);
    }
    _used.add(exchange);
    return ResponseBody.fromString(
      exchange.body,
      exchange.status,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=UTF-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Passes calls to a live JDownloader and records them while [recording].
final class RecordingAdapter implements HttpClientAdapter {
  final _live = IOHttpClientAdapter();

  /// The recorded exchanges.
  final exchanges = <Exchange>[];

  /// Whether calls are recorded; setting up a scenario is not.
  bool recording = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final response = await _live.fetch(options, requestStream, cancelFuture);
    final bytes = await response.stream.expand((chunk) => chunk).toList();
    final body = utf8.decode(bytes);
    if (recording) {
      final call = _callOf(options);
      exchanges.add(
        Exchange(
          path: call.path,
          params: call.params,
          status: response.statusCode,
          body: body,
        ),
      );
    }
    return ResponseBody.fromString(
      body,
      response.statusCode,
      headers: response.headers,
    );
  }

  /// Writes the recorded exchanges as a scenario and starts a new one.
  ///
  /// [name] the scenario's name.
  void save(String name) {
    File(fixturePath(name)).writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(exchanges)}\n',
    );
    exchanges.clear();
  }

  @override
  void close({bool force = false}) => _live.close(force: force);
}

/// The path of a recorded scenario.
///
/// [name] the scenario's name.
String fixturePath(String name) => 'test/fixtures/jdownloader/$name.json';
