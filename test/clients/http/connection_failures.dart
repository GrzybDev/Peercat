import 'dart:io';

import 'package:dio/dio.dart';

const _closed = 'Connection closed before full header was received';
const _refused = 'Connection refused';

/// What dio reports for a request on a connection the server closed, as a
/// server does with one kept open after an earlier request.
///
/// [options] the request.
DioException closedConnection(RequestOptions options) =>
    DioException.connectionError(
      requestOptions: options,
      reason: _closed,
      error: const HttpException(_closed),
    );

/// What dio reports for a request to an address where nothing listens.
///
/// [options] the request.
DioException refusedConnection(RequestOptions options) =>
    DioException.connectionError(
      requestOptions: options,
      reason: _refused,
      error: const SocketException(_refused),
    );

/// Runs [body] where no connection can be opened and returns every
/// [HttpClient] it created, so that a test sees how production code sets up
/// its clients without reaching any server.
///
/// [body] the code under test.
Future<List<HttpClient>> runOffline(Future<void> Function() body) async {
  final offline = _Offline();
  await HttpOverrides.runWithHttpOverrides(body, offline);
  return offline.clients;
}

final class _Offline extends HttpOverrides {
  final clients = <HttpClient>[];

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context)
      ..connectionFactory = (_, _, _) =>
          Future.error(const SocketException('No network'));
    clients.add(client);
    return client;
  }
}
