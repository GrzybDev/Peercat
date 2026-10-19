import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:peercat/clients/download_client.dart';

/// The HTTP connection to one server, with its credentials and trusted
/// certificate.
final class ServerHttp {
  /// Creates the connection.
  ///
  /// [baseUri] the address requests are relative to.
  /// [timeout] how long to wait for a connection and for each answer.
  /// [username] the user name for HTTP authentication, if any.
  /// [password] the password for HTTP authentication, if any.
  /// [pinnedCertificate] the SHA-256 fingerprint of a trusted self-signed
  /// certificate, if any.
  new({
    required Uri baseUri,
    Duration timeout = const Duration(seconds: 15),
    String? username,
    String? password,
    String? pinnedCertificate,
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

  final String? _pinnedCertificate;
  X509Certificate? _rejectedCertificate;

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
      _ => Unreachable(error.error ?? error),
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

  HttpClient _createClient() =>
      HttpClient()
        ..badCertificateCallback = (certificate, host, port) {
          if (_pinnedCertificate == fingerprintOf(certificate)) return true;
          _rejectedCertificate = certificate;
          return false;
        };

  static String _basicAuth(String username, String? password) =>
      'Basic ${base64Encode(utf8.encode('$username:${password ?? ''}'))}';
}
