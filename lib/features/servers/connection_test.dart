import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/connection_probe.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_client.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_transport.dart';
import 'package:peercat/domain/server.dart';

/// A step of a connection test, in the order they run: a server at an
/// address takes the steps from [dns] to [login], a device of a
/// My.JDownloader account those from [account] to [direct], and both end
/// with [version].
enum ProbeStep {
  /// Looking up the host's address.
  dns,

  /// Opening a connection to the port.
  connection,

  /// Checking the TLS certificate, for HTTPS only.
  tls,

  /// Signing in.
  login,

  /// Signing in to the My.JDownloader account.
  account,

  /// Reaching the device through My.JDownloader.
  device,

  /// Trying the addresses the device offers for a direct connection.
  direct,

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

  /// What the device offered for a direct connection and what trying it
  /// gave, after the direct connection step; null when the check failed.
  final DirectConnectionReport? direct,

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
  new({required this.address, required this._connect, this.pinned})
    : steps = const [.dns, .connection, .tls, .login, .version],
      device = null,
      preferDirect = false,
      _session = null,
      _client = null;

  /// Prepares the test of a device of a My.JDownloader account.
  ///
  /// [session] the account's session, closed with the test.
  /// [device] the device.
  /// [preferDirect] whether the device is called directly when it can be.
  /// [directHttp] opens a connection to one of the device's addresses; tests
  /// replace it.
  factory myJDownloader({
    required MyJDownloaderSession session,
    required MyJDownloaderDevice device,
    required bool preferDirect,
    ServerHttp Function(Uri address)? directHttp,
  }) => ConnectionTest._device(
    session: session,
    device: device,
    preferDirect: preferDirect,
    client: JDownloaderClient(
      'test',
      MyJDownloaderTransport(
        session,
        device.id,
        preferDirect: preferDirect,
        directHttp: directHttp,
      ),
    ),
  );

  new _device({
    required MyJDownloaderSession this._session,
    required MyJDownloaderDevice this.device,
    required this.preferDirect,
    required JDownloaderClient client,
  }) : address = myJDownloaderServer,
       steps = const [.account, .device, .direct, .version],
       _connect = ((_) => client.connect()),
       _client = client;

  /// The API's address, or My.JDownloader's for a device of an account.
  final Uri address;

  /// The steps of this test, in the order they run.
  final List<ProbeStep> steps;

  /// The device of a My.JDownloader account under test, if it is one.
  final MyJDownloaderDevice? device;

  /// Whether the device is called directly when it can be.
  final bool preferDirect;

  final Future<ServerInfo> Function(String? pinned) _connect;
  final MyJDownloaderSession? _session;
  final JDownloaderClient? _client;

  /// The fingerprint of the certificate the user trusts, if any.
  String? pinned;

  /// The outcome of each step.
  late final Map<ProbeStep, ProbeResult> results = {
    for (final step in steps) step: const ProbeResult(),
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
    for (final step in steps) {
      results[step] = const ProbeResult();
    }
    _changed();
    try {
      if ((_session, device, _client) case (
        final session?,
        final device?,
        final client?,
      )) {
        await _deviceSteps(session, device, client);
      } else {
        await _steps();
      }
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

  Future<void> _deviceSteps(
    MyJDownloaderSession session,
    MyJDownloaderDevice device,
    JDownloaderClient client,
  ) async {
    final listed = await _call(.account, session.devices);
    if (listed == null) return;
    _pass(.account, listed.took);
    final answered = await _call(.device, () async {
      if (!listed.value.any((other) => other.id == device.id)) {
        throw const Unreachable('The device is not in the account');
      }
      await session.callDevice(
        session.relay,
        device.id,
        '/device/ping',
        const [],
      );
    });
    if (answered == null) return;
    _pass(.device, answered.took);
    await Future.wait([_checkDirect(client), _readVersion()]);
  }

  Future<void> _checkDirect(JDownloaderClient client) async {
    if (!preferDirect) {
      results[.direct] = const ProbeResult(status: .skipped);
      _changed();
      return;
    }
    results[.direct] = const ProbeResult(status: .running);
    _changed();
    final watch = Stopwatch()..start();
    DirectConnectionReport? report;
    try {
      report = await client.checkDirectConnection();
    } on Exception {
      // Calls keep going through My.JDownloader, so a check that cannot run
      // leaves the connection as it is.
    }
    results[.direct] = ProbeResult(
      status: .passed,
      took: watch.elapsed,
      direct: report,
    );
    _changed();
  }

  Future<void> _readVersion() async {
    final read = await _call(.version, () => _connect(null));
    if (read == null) return;
    info = read.value;
    _pass(.version, read.took);
  }

  Future<ProbeTiming<T>?> _call<T>(
    ProbeStep step,
    Future<T> Function() call,
  ) async {
    results[step] = const ProbeResult(status: .running);
    _changed();
    final watch = Stopwatch()..start();
    try {
      return (value: await call(), took: watch.elapsed);
    } on Exception catch (failure) {
      _fail(step, failure);
      return null;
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
    _client?.close().ignore();
    super.dispose();
  }
}
