import 'dart:async';
import 'dart:io';

import 'package:peercat/clients/http/server_http.dart';

/// What a check of one step found, with how long it took.
typedef ProbeTiming<T> = ({T value, Duration took});

/// A server's TLS certificate as the check saw it.
final class const CertificateFacts({
  /// The SHA-256 fingerprint in hexadecimal.
  required final String sha256,

  /// The certificate's subject, such as `CN=seedbox.example.net`.
  required final String subject,

  /// Who issued it.
  required final String issuer,

  /// When it stops being valid.
  required final DateTime validUntil,

  /// Whether the system trusts it, or it matches the pinned fingerprint.
  required final bool trusted,
}) {
  /// Creates the facts.
  this;
}

/// Why a step of the check failed.
final class ProbeFailure implements Exception {
  /// Creates the failure.
  ///
  /// [cause] the underlying error.
  const new(this.cause);

  /// The underlying error.
  final Object cause;

  @override
  String toString() => '$cause';
}

/// Checks the way to a server one step at a time, so that a failure says
/// where the connection breaks: name lookup, connection, TLS.
abstract final class ConnectionProbe {
  static const _timeout = Duration(seconds: 6);

  /// Looks up the host's addresses.
  ///
  /// [host] the host name or address.
  static Future<ProbeTiming<List<InternetAddress>>> lookup(String host) =>
      _timed(() async {
        final literal = InternetAddress.tryParse(host);
        if (literal != null) return [literal];
        final found = await InternetAddress.lookup(host).timeout(_timeout);
        if (found.isEmpty) throw const SocketException('No address');
        return found;
      });

  /// Opens and closes a TCP connection.
  ///
  /// [address] the address to reach.
  /// [port] the port.
  static Future<ProbeTiming<void>> connect(InternetAddress address, int port) =>
      _timed(() async {
        final socket = await Socket.connect(address, port, timeout: _timeout);
        socket.destroy();
      });

  /// Starts a TLS session and reports the server's certificate.
  ///
  /// [host] the host name the certificate should be for.
  /// [port] the port.
  /// [pinned] the SHA-256 fingerprint the user trusted before, if any.
  static Future<ProbeTiming<CertificateFacts>> certificate(
    String host,
    int port, {
    String? pinned,
  }) => _timed(() async {
    X509Certificate? rejected;
    try {
      final socket = await SecureSocket.connect(
        host,
        port,
        timeout: _timeout,
        onBadCertificate: (certificate) {
          rejected = certificate;
          return pinned != null &&
              ServerHttp.fingerprintOf(certificate) == pinned.toLowerCase();
        },
      );
      final certificate = socket.peerCertificate ?? rejected;
      socket.destroy();
      if (certificate == null) throw const HandshakeException('No certificate');
      return _facts(certificate, trusted: true);
    } on HandshakeException {
      final certificate = rejected;
      if (certificate == null) rethrow;
      return _facts(certificate, trusted: false);
    }
  });

  static CertificateFacts _facts(
    X509Certificate certificate, {
    required bool trusted,
  }) => CertificateFacts(
    sha256: ServerHttp.fingerprintOf(certificate),
    subject: certificate.subject,
    issuer: certificate.issuer,
    validUntil: certificate.endValidity,
    trusted: trusted,
  );

  static Future<ProbeTiming<T>> _timed<T>(Future<T> Function() step) async {
    final watch = Stopwatch()..start();
    try {
      final value = await step();
      return (value: value, took: watch.elapsed);
    } on TimeoutException catch (error) {
      throw ProbeFailure(error);
    } on SocketException catch (error) {
      throw ProbeFailure(error);
    } on HandshakeException catch (error) {
      throw ProbeFailure(error);
    }
  }
}
