import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';

import 'connection_failures.dart';

typedef _Answer = ResponseBody Function(RequestOptions options);

/// Answers each request with the next of its answers.
final class _Server implements HttpClientAdapter {
  new(this._answers);

  final List<_Answer> _answers;

  /// How many requests set out.
  int sent = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => _answers[sent++](options);

  @override
  void close({bool force = false}) {}
}

const _body = '{"result":"success","arguments":{}}';

ResponseBody _success(RequestOptions _) => ResponseBody.fromString(_body, 200);

_Answer _status(int status) =>
    (_) => ResponseBody.fromString('$status', status);

_Answer _throws(DioException Function(RequestOptions options) failure) =>
    (options) => throw failure(options);

// What dio reports for a write to a connection the server has reset.
DioException _brokenPipe(RequestOptions options) => DioException(
  requestOptions: options,
  error: const SocketException('Broken pipe', osError: OSError('', 32)),
);

DioException _timedOut(RequestOptions options) => DioException.receiveTimeout(
  timeout: const Duration(seconds: 15),
  requestOptions: options,
);

Matcher _unreachable({required bool notConnected}) => isA<Unreachable>().having(
  (failure) => failure.notConnected,
  'notConnected',
  notConnected,
);

void main() {
  late _Server server;
  late ServerHttp http;

  void answer(List<_Answer> answers) {
    server = _Server(answers);
    http = ServerHttp(baseUri: Uri.parse('http://127.0.0.1:9091/rpc'))
      ..dio.httpClientAdapter = server;
  }

  Future<Response<String>> post({required bool readOnly}) => http.post(
    '',
    readOnly: readOnly,
    data: '{"method":"torrent_get"}',
    options: Options(responseType: .plain),
  );

  Matcher fails(Matcher failure) =>
      throwsA(isA<DioException>().having(http.failureOf, 'failure', failure));

  group('post', () {
    for (final (name, broken) in [
      ('closed before the answer came', closedConnection),
      ('broke while the request was written', _brokenPipe),
    ]) {
      test('sends a read once more when its connection $name', () async {
        answer([_throws(broken), _success]);

        final response = await post(readOnly: true);

        expect(response.data, _body);
        expect(server.sent, 2);
      });
    }

    test('never sends a change twice', () async {
      answer([_throws(closedConnection), _success]);

      await expectLater(
        post(readOnly: false),
        fails(_unreachable(notConnected: false)),
      );
      expect(server.sent, 1);
    });

    test('reports Unreachable when the second try breaks too', () async {
      answer([_throws(closedConnection), _throws(closedConnection), _success]);

      await expectLater(post(readOnly: true), fails(isA<Unreachable>()));
      expect(server.sent, 2);
    });

    for (final (name, failure, reported) in <(String, _Answer, Matcher)>[
      (
        'could not connect',
        _throws(refusedConnection),
        _unreachable(notConnected: true),
      ),
      ('got no answer in time', _throws(_timedOut), isA<TimedOut>()),
      ('was refused with 401', _status(401), isA<Unauthorized>()),
      ('was refused with 403', _status(403), isA<Unauthorized>()),
    ]) {
      test('does not repeat a read that $name', () async {
        answer([failure, _success]);

        await expectLater(post(readOnly: true), fails(reported));
        expect(server.sent, 1);
      });
    }
  });

  group('against a server that closes a kept connection under the second '
      'request', () {
    late HttpServer httpServer;
    late ServerHttp live;
    // The client's port of each request tells its connection.
    final connections = <int>[];

    setUp(() async {
      connections.clear();
      httpServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
        ..listen((request) async {
          connections.add(request.connectionInfo!.remotePort);
          await request.drain<void>();
          final response = request.response;
          if (connections.length == 2) {
            (await response.detachSocket(writeHeaders: false)).destroy();
          } else {
            response.write(_body);
            await response.close();
          }
        });
      live = ServerHttp(
        baseUri: Uri.parse('http://127.0.0.1:${httpServer.port}'),
      );
    });

    tearDown(() async {
      live.dio.close(force: true);
      await httpServer.close(force: true);
    });

    Future<Response<String>> postLive({required bool readOnly}) => live.post(
      '/rpc',
      readOnly: readOnly,
      data: '{}',
      options: Options(responseType: .plain),
    );

    test('sends the read again on a new connection', () async {
      await postLive(readOnly: true);

      final response = await postLive(readOnly: true);

      expect(response.data, _body);
      expect(connections, hasLength(3));
      expect(connections[1], connections[0], reason: 'kept open');
      expect(connections[2], isNot(connections[0]));
    });

    test('reports a change as Unreachable without sending it again', () async {
      await postLive(readOnly: true);

      await expectLater(
        postLive(readOnly: false),
        throwsA(
          isA<DioException>().having(
            live.failureOf,
            'failure',
            _unreachable(notConnected: false),
          ),
        ),
      );
      expect(connections, hasLength(2));
    });
  });

  test('opens no more connections than allowed and queues the other '
      'requests', () async {
    final connections = <int>{};
    var open = 0;
    var most = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((request) async {
        connections.add(request.connectionInfo!.remotePort);
        most = max(most, ++open);
        await request.drain<void>();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        open--;
        request.response.write(_body);
        await request.response.close();
      });
    final capped = ServerHttp(
      baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      maxConnections: 2,
    );
    addTearDown(() async {
      capped.dio.close(force: true);
      await server.close(force: true);
    });

    final answers = await Future.wait([
      for (var i = 0; i < 5; i++)
        capped.post(
          '/rpc',
          readOnly: true,
          data: '{}',
          options: Options(responseType: .plain),
        ),
    ]);

    expect([for (final answer in answers) answer.data], everyElement(_body));
    expect(most, 2);
    expect(connections, hasLength(2));
  });

  test('sends a read once when the answer is not HTTP, as from another '
      'service on a wrong port', () async {
    var connections = 0;
    final service = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(service.close);
    service.listen((socket) {
      connections++;
      var answered = false;
      socket.listen((_) async {
        if (answered) return;
        answered = true;
        socket.write('SSH-2.0-Server_1.0\r\n');
        await socket.close();
      });
    });
    final ssh = ServerHttp(
      baseUri: Uri.parse('http://127.0.0.1:${service.port}'),
    );
    addTearDown(() => ssh.dio.close(force: true));

    await expectLater(
      ssh.post(
        '/rpc',
        readOnly: true,
        data: '{}',
        options: Options(responseType: .plain),
      ),
      throwsA(
        isA<DioException>().having(
          ssh.failureOf,
          'failure',
          _unreachable(notConnected: false),
        ),
      ),
    );
    expect(connections, 1);
  });

  test('reports a request that could not open a connection as never having '
      'reached the server', () async {
    final offline = ServerHttp(baseUri: Uri.parse('http://127.0.0.1:9091'));
    addTearDown(() => offline.dio.close(force: true));

    await runOffline(
      () => expectLater(
        offline.post('/rpc', readOnly: false, data: '{}'),
        throwsA(
          isA<DioException>().having(
            offline.failureOf,
            'failure',
            _unreachable(notConnected: true),
          ),
        ),
      ),
    );
  });

  test('keeps an unused connection open for the time it was given', () {
    final http = ServerHttp(
      baseUri: Uri.parse('http://127.0.0.1:9091/rpc'),
      idleTimeout: const Duration(seconds: 40),
    );
    final adapter = http.dio.httpClientAdapter as IOHttpClientAdapter;

    final client = adapter.createHttpClient!();
    addTearDown(client.close);

    expect(client.idleTimeout, const Duration(seconds: 40));
  });
}
