import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/connection_probe.dart';
import 'package:peercat/domain/server.dart';

/// A step of the connection test, in the order they run.
enum ProbeStep {
  /// Looking up the host's address.
  dns,

  /// Opening a connection to the port.
  connection,

  /// Checking the TLS certificate, for HTTPS only.
  tls,

  /// Signing in.
  login,

  /// Reading the program and its version.
  version,
}

/// How a step of the connection test ended.
enum ProbeStatus {
  /// Not run yet.
  pending,

  /// Running now.
  running,

  /// Passed.
  passed,

  /// Waits for the user, as for an untrusted certificate.
  waiting,

  /// Failed.
  failed,

  /// Not needed, as TLS for plain HTTP.
  skipped,
}

/// One step's outcome with what it found.
@immutable
final class const ProbeResult({
  /// How the step ended.
  final ProbeStatus status = .pending,

  /// How long the step took.
  final Duration? took,

  /// The address the host name led to, after the DNS step.
  final InternetAddress? address,

  /// Why the step failed.
  final Object? failure,
}) {
  /// Creates the outcome.
  this;
}

/// Tests the way to a server step by step, so that a failure names the
/// step where the connection broke, and offers to trust a self-signed
/// certificate on first use.
class ConnectionTest extends ChangeNotifier {
  /// Prepares the test of one address.
  ///
  /// [address] the API's address.
  /// [_connect] signs in with the certificate fingerprint to accept and
  /// reads what the server is.
  /// [pinned] the fingerprint trusted before, if any.
  new({required this.address, required this._connect, this.pinned});

  /// The API's address.
  final Uri address;

  final Future<ServerInfo> Function(String? pinned) _connect;

  /// The fingerprint of the certificate the user trusts, if any.
  String? pinned;

  /// The outcome of each step.
  final Map<ProbeStep, ProbeResult> results = {
    for (final step in ProbeStep.values) step: const ProbeResult(),
  };

  /// The certificate the server showed, for HTTPS.
  CertificateFacts? certificate;

  /// What the server is, once the test passed.
  ServerInfo? info;

  bool _running = false;
  bool _disposed = false;

  /// Whether every step passed.
  bool get passed => info != null;

  /// Whether a step failed or waits for the user.
  bool get stopped => results.values.any(
    (result) => result.status == .failed || result.status == .waiting,
  );

  /// Runs the steps from the first.
  Future<void> run() async {
    if (_running) return;
    _running = true;
    info = null;
    for (final step in ProbeStep.values) {
      results[step] = const ProbeResult();
    }
    _changed();
    try {
      await _steps();
    } finally {
      _running = false;
    }
  }

  /// Trusts the certificate the server showed and runs the test again.
  Future<void> trust() async {
    pinned = certificate?.sha256;
    await run();
  }

  Future<void> _steps() async {
    final host = address.host;
    final found = await _step(.dns, () => ConnectionProbe.lookup(host));
    if (found == null) return;
    final ip = found.value.first;
    results[.dns] = ProbeResult(status: .passed, took: found.took, address: ip);
    _changed();
    if (await _step(
          .connection,
          () => ConnectionProbe.connect(ip, address.port),
        )
        case final reached?) {
      _pass(.connection, reached.took);
    } else {
      return;
    }
    if (address.scheme == 'https') {
      final checked = await _step(
        .tls,
        () => ConnectionProbe.certificate(host, address.port, pinned: pinned),
      );
      if (checked == null) return;
      certificate = checked.value;
      if (!checked.value.trusted) {
        results[.tls] = ProbeResult(status: .waiting, took: checked.took);
        _changed();
        return;
      }
      _pass(.tls, checked.took);
    } else {
      results[.tls] = const ProbeResult(status: .skipped);
    }
    results[.login] = const ProbeResult(status: .running);
    _changed();
    final watch = Stopwatch()..start();
    try {
      final info = await _connect(pinned);
      _pass(.login, watch.elapsed);
      this.info = info;
      _pass(.version, Duration.zero);
    } on Unauthorized catch (failure) {
      _fail(.login, failure);
    } on ProtocolError catch (failure) {
      _pass(.login, watch.elapsed);
      _fail(.version, failure);
    } on ClientFailure catch (failure) {
      _fail(.login, failure);
    }
  }

  Future<ProbeTiming<T>?> _step<T>(
    ProbeStep step,
    Future<ProbeTiming<T>> Function() check,
  ) async {
    results[step] = const ProbeResult(status: .running);
    _changed();
    try {
      return await check();
    } on ProbeFailure catch (failure) {
      _fail(step, failure.cause);
      return null;
    }
  }

  void _pass(ProbeStep step, Duration took) {
    results[step] = ProbeResult(
      status: .passed,
      took: took,
      address: results[step]?.address,
    );
    _changed();
  }

  void _fail(ProbeStep step, Object failure) {
    results[step] = ProbeResult(status: .failed, failure: failure);
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
