import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_transport.dart';

/// Calls JDownloader's local API, which has neither authentication nor
/// encryption of its own.
final class JdLocalTransport implements JdTransport {
  /// Creates the transport.
  ///
  /// [http] the connection to the API's address, through an authenticating
  /// proxy when it is not on this computer.
  new(ServerHttp http) : _http = http;

  final ServerHttp _http;

  @override
  String get route => _http.dio.options.baseUrl;

  @override
  bool get reachesDevice => true;

  @override
  Future<void> open() async {}

  @override
  Future<Object?> call(
    String path,
    List<Object?> params, {
    Duration? timeout,
    CancelToken? cancelToken,
  }) async {
    final Response<String> response;
    try {
      // The parameters stay native JSON values here: the local API encodes
      // each of them again, unlike My.JDownloader.
      response = await _http.post(
        path,
        readOnly: readsOnly(path),
        data: jsonEncode({'url': path, 'params': params, 'apiVer': 1}),
        cancelToken: cancelToken,
        options: Options(
          contentType: Headers.jsonContentType,
          responseType: .plain,
          receiveTimeout: timeout,
          validateStatus: (_) => true,
        ),
      );
    } on DioException catch (error) {
      throw _http.failureOf(error);
    }
    final json = jsonObjectOf(response.data);
    final status = response.statusCode;
    if (status == HttpStatus.ok && json != null) return json['data'];
    throw switch ((status, json?['type'])) {
      (_, final String type) => JdError(type, json?['data']),
      (HttpStatus.unauthorized || HttpStatus.forbidden, _) =>
        const Unauthorized(),
      (HttpStatus.ok, _) => const ProtocolError('Not a JSON object'),
      _ => ServerError('HTTP $status'),
    };
  }

  @override
  Future<void> close() async => _http.dio.close(force: true);
}
