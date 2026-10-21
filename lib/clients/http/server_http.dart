import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:peercat/clients/download_client.dart';

/// How Peercat names itself to servers, such as `Peercat/1.0.0 (Windows)`:
/// the user agent of every request and the app key of My.JDownloader, whose
/// devices show it as the session's app.
///
/// [version] Peercat's version.
/// [os] the operating system, as `Platform.operatingSystem` names it.
String clientIdentifier({required String version, required String os}) =>
    'Peercat/$version (${_systemNames[os] ?? os})';

const _systemNames = {
  'windows': 'Windows',
  'linux': 'Linux',
  'android': 'Android',
};

/// Makes every HTTP client of the process send Peercat's identifier as its
/// user agent.
final class IdentifiedHttp extends HttpOverrides {
  /// Creates the overrides.
  ///
  /// [userAgent] the identifier, from [clientIdentifier].
  new(this.userAgent);

  /// The identifier every client sends.
  final String userAgent;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..userAgent = userAgent;
}

/// The HTTP connection to one server, with its credentials and trusted
/// certificate.
final class ServerHttp {
  /// Creates the connection.
  ///
  /// [baseUri] the address requests are relative to.
  /// [timeout] how long to wait for a connection and for each answer.
  /// [_idleTimeout] how long an unused connection stays open for the next
  /// request.
  /// [username] the user name for HTTP authentication, if any.
  /// [password] the password for HTTP authentication, if any.
  /// [pinnedCertificate] the SHA-256 fingerprint of a trusted self-signed
  /// certificate, if any.
  /// [_maxConnections] how many connections may be open at once; more
  /// requests wait for one to be free.
  new({
    required Uri baseUri,
    Duration timeout = const Duration(seconds: 15),
    this._idleTimeout = const Duration(seconds: 15),
    String? username,
    String? password,
    String? pinnedCertificate,
    this._maxConnections,
  }) : _pinnedCertificate = pinnedCertificate?.toLowerCase() {
    dio = Dio(
      BaseOptions(
        baseUrl: baseUri.toString(),
        connectTimeout: timeout,
        receiveTimeout: timeout,
        sendTimeout: timeout,
        // Sent with every request: Transmission locks out clients that keep
        // retrying after a 401, so there is no challenge round trip.
        headers: {
          if (username != null)
            HttpHeaders.authorizationHeader: _basicAuth(username, password),
        },
      ),
    )..httpClientAdapter = IOHttpClientAdapter(createHttpClient: _createClient);
  }

  /// The client requests go through.
  late final Dio dio;

  final Duration _idleTimeout;
  final int? _maxConnections;
  final String? _pinnedCertificate;
  X509Certificate? _rejectedCertificate;

  /// Posts a request and returns the answer; a request that only reads is
  /// sent once more when its connection broke under it, as a connection does
  /// when the server has just closed it after an earlier request.
  ///
  /// [path] the path, relative to the server's address.
  /// [readOnly] whether the request changes nothing on the server, which
  /// may then get it twice.
  /// [data] the request's body.
  /// [options] the request's options.
  /// [cancelToken] cancels the request.
  Future<Response<String>> post(
    String path, {
    required bool readOnly,
    Object? data,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    Future<Response<String>> send() => dio.post<String>(
      path,
      data: data,
      options: options,
      cancelToken: cancelToken,
    );
    try {
      return await send();
    } on DioException catch (error) {
      if (!readOnly || !_brokeUnderRequest(error)) rethrow;
    }
    return await send();
  }

  /// Translates a failed request into the reason shown to the user.
  ///
  /// [error] the failure from [dio].
  ClientFailure failureOf(DioException error) {
    final rejected = _rejectedCertificate;
    if (error.type == .badCertificate ||
        (rejected != null && error.error is HandshakeException)) {
      return UntrustedCertificate(
        sha256: rejected == null ? '' : fingerprintOf(rejected),
        subject: rejected?.subject ?? '',
      );
    }
    return switch (error.type) {
      .connectionTimeout || .sendTimeout || .receiveTimeout => const TimedOut(),
      .badResponse => switch (error.response?.statusCode) {
        401 || 403 => const Unauthorized(),
        429 => RateLimited(retryAfter: retryAfterOf(error.response)),
        _ => ServerError(error.response?.statusMessage ?? '${error.response}'),
      },
      _ => Unreachable(
        error.error ?? error,
        notConnected: _notConnected(error),
      ),
    };
  }

  /// Returns a certificate's SHA-256 fingerprint in hexadecimal.
  ///
  /// [certificate] the certificate.
  static String fingerprintOf(X509Certificate certificate) =>
      sha256.convert(certificate.der).toString();

  /// Returns how long a server asks to wait in its `Retry-After` header.
  ///
  /// [response] the server's answer, if any.
  static Duration? retryAfterOf(Response<dynamic>? response) {
    final seconds = int.tryParse(
      response?.headers.value(HttpHeaders.retryAfterHeader) ?? '',
    );
    return seconds == null ? null : Duration(seconds: seconds);
  }

  // dio reports a connection that could not open as a connection error with
  // a SocketException, and one that broke under the request as a connection
  // error with an HttpException or an unknown error with a SocketException.
  // A fresh connection the server dropped unanswered looks the same, so a
  // read may go out twice. A reply that is not HTTP is an unknown error with
  // an HttpException, which a second try would not get past.
  static bool _brokeUnderRequest(DioException error) => switch (error) {
    DioException(type: .connectionError, error: HttpException()) => true,
    DioException(type: .unknown, error: SocketException()) => true,
    _ => false,
  };

  static bool _notConnected(DioException error) => switch (error) {
    DioException(type: .connectionError, error: SocketException()) => true,
    _ => false,
  };

  HttpClient _createClient() => HttpClient()
    ..idleTimeout = _idleTimeout
    ..maxConnectionsPerHost = _maxConnections
    ..badCertificateCallback = (certificate, host, port) {
      if (_pinnedCertificate == fingerprintOf(certificate)) return true;
      _rejectedCertificate = certificate;
      return false;
    };

  static String _basicAuth(String username, String? password) =>
      'Basic ${base64Encode(utf8.encode('$username:${password ?? ''}'))}';
}
