import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:peercat/clients/download_client.dart';

/// How long an unused connection to JDownloader or My.JDownloader stays
/// open: above the minute between polls in the tray, so that polls share
/// their connections.
const jdIdleTimeout = Duration(seconds: 70);

/// Whether a method of JDownloader's API only reads, so that JDownloader may
/// get a call to it twice; besides `version` and `ping`, the API names its
/// reading methods get, query, list or is, alone or followed by a
/// capitalised word, as in `listEnum`.
///
/// [path] the namespace and method, such as `/downloadsV2/queryLinks`.
bool readsOnly(String path) => _reader.hasMatch(path);

final _reader = RegExp(r'/((get|query|list|is)([A-Z]\w*)?|version|ping)$');

/// One way of calling JDownloader's API: through My.JDownloader, directly in
/// the network or through the local API.
abstract interface class JdTransport {
  /// Where calls go, for example the relay or the device's address.
  String get route;

  /// Whether calls reach the device without the relay, so long polls for
  /// events cost nothing.
  bool get reachesDevice;

  /// Makes sure JDownloader can be called, before the first call of a
  /// connection; throws a [ClientFailure] when it cannot.
  Future<void> open();

  /// Calls a method of JDownloader's API.
  ///
  /// [path] the namespace and method, such as `/downloadsV2/queryLinks`.
  /// [params] the method's parameters in their order.
  /// [timeout] how long to wait for the answer, for calls that wait longer
  /// than usual.
  /// [cancelToken] cancels the call.
  ///
  /// Returns the method's result. Throws a [ClientFailure], or a [JdError]
  /// for an error JDownloader reported.
  Future<Object?> call(
    String path,
    List<Object?> params, {
    Duration? timeout,
    CancelToken? cancelToken,
  });

  /// Releases the connection.
  Future<void> close();
}

/// An error JDownloader reported for a call.
final class JdError implements Exception {
  /// Creates the error.
  ///
  /// [type] the error's type, such as `FILE_NOT_FOUND`.
  /// [data] the details JDownloader added, if any.
  const new(this.type, [this.data]);

  /// The error's type, such as `FILE_NOT_FOUND`.
  final String type;

  /// The details JDownloader added, if any.
  final Object? data;

  @override
  String toString() => data == null ? type : '$type: $data';
}

/// Decodes a JSON object, or returns null for anything else.
///
/// [text] the JSON text.
Map<String, Object?>? jsonObjectOf(String? text) {
  try {
    return switch (jsonDecode(text ?? '')) {
      final Map<String, Object?> json => json,
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

/// Hands out request ids, which must grow with every call.
final class RequestIds {
  int _last = 0;

  /// Returns the next id: the current time in milliseconds, or one more than
  /// the previous id when calls come faster.
  int next() => _last = max(_last + 1, DateTime.now().millisecondsSinceEpoch);
}
