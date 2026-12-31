import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_transport.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';

/// What a device offered for a direct connection and what trying it gave.
final class const DirectConnectionReport({
  /// The device's direct connection mode as JDownloader names it: `NONE`,
  /// `LAN`, `LAN_WAN_MANUAL` or `LAN_WAN_UPNP`.
  required final String mode,

  /// The addresses the device offered, each with what trying it gave.
  required final List<DirectAddressCheck> addresses,
}) {
  /// Creates the report.
  this;
}

/// One address a device offered for a direct connection.
final class const DirectAddressCheck({
  /// The host, an IP address as the device reports it.
  required final String host,

  /// The port.
  required final int port,

  /// The address that answered, with its scheme, or null when none did.
  final Uri? reached,

  /// How long the address took to answer, when it did.
  final Duration? took,

  /// Why the last try failed, when the address did not answer.
  final Exception? failure,
}) {
  /// Creates the check.
  this;
}

/// Calls a device of a My.JDownloader account directly in the network when
/// the device can be reached that way, otherwise through the relay.
final class MyJDownloaderTransport implements JdTransport {
  /// Creates the transport.
  ///
  /// [session] the account's session.
  /// [_device] the device.
  /// [preferDirect] whether to look for a direct connection.
  /// [_uniqueName] whether no other server's device has this one's name, so
  /// that the name alone finds the device when its id changes.
  /// [directHttp] opens a connection to one of the device's addresses; tests
  /// replace it.
  new(
    MyJDownloaderSession session,
    this._device, {
    required this.preferDirect,
    this._uniqueName = true,
    ServerHttp Function(Uri address)? directHttp,
  }) : _session = session,
       _directHttp = directHttp ?? _openDirect;

  static const _probeTimeout = Duration(seconds: 4);
  static const _callTimeout = Duration(seconds: 20);
  static const _probeInterval = Duration(minutes: 5);

  final MyJDownloaderSession _session;
  final bool _uniqueName;
  MyJDownloaderDevice _device;

  /// Whether the transport looks for a direct connection.
  final bool preferDirect;

  final ServerHttp Function(Uri address) _directHttp;
  ServerHttp? _direct;
  DateTime? _nextProbe;
  Future<void>? _probe;
  var _closed = false;

  @override
  String get route => (_direct ?? _session.relay).dio.options.baseUrl;

  @override
  bool get reachesDevice => _direct != null;

  // JDownloader gets a new id when its Docker container is recreated, as an
  // update does, or its system is upgraded, and only its name stays. The
  // relay holds calls to an id that is gone for longer than they wait.
  @override
  Future<void> open() async {
    final devices = await _session.devices();
    if (devices.any((device) => device.id == _device.id)) return;
    _device =
        devices
            .where(
              (device) =>
                  _uniqueName &&
                  device.type == _device.type &&
                  device.name == _device.name,
            )
            .singleOrNull ??
        (throw const Unreachable('The device is not in the account'));
  }

  @override
  Future<Object?> call(
    String path,
    List<Object?> params, {
    Duration? timeout,
    CancelToken? cancelToken,
  }) async {
    await _probeWhenDue();
    if (_direct case final direct?) {
      try {
        return await _session.callDevice(
          direct,
          _device.id,
          path,
          params,
          timeout: timeout ?? _callTimeout,
          cancelToken: cancelToken,
        );
      } on Unreachable catch (failure) {
        _dropDirect();
        if (cancelToken?.isCancelled ?? false) rethrow;
        // A change whose connection broke under it may have been carried
        // out, so the relay repeats only reads and changes that never
        // reached the device.
        if (!failure.notConnected && !readsOnly(path)) rethrow;
      } on Unauthorized {
        // The device caches a failed check of the session for a minute, so
        // only the relay can tell whether the session really ended.
        _dropDirect();
      } on TimedOut {
        _dropDirect();
        rethrow;
      }
    }
    return await _session.callDevice(
      _session.relay,
      _device.id,
      path,
      params,
      timeout: timeout,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<void> close() async {
    _closed = true;
    _direct?.dio.close(force: true);
    _session.relay.dio.close(force: true);
  }

  Future<void> _probeWhenDue() {
    final next = _nextProbe;
    if (!preferDirect ||
        _direct != null ||
        (next != null && DateTime.now().isBefore(next))) {
      return Future.value();
    }
    return _probe ??= _findDirect().whenComplete(() => _probe = null);
  }

  Future<void> _findDirect() async {
    _nextProbe = DateTime.now().add(_probeInterval);
    try {
      final direct = await _firstReachable(
        _addressesOf(await _directConnectionInfos()),
      );
      // A device found after close() would keep its connection open.
      if (_closed) {
        direct?.dio.close(force: true);
      } else {
        _direct = direct;
      }
    } on Exception {
      // Calls stay on the relay, which reports a lasting failure itself.
    }
  }

  Future<Object?> _directConnectionInfos() => _session.callDevice(
    _session.relay,
    _device.id,
    '/device/getDirectConnectionInfos',
    const [],
    timeout: _probeTimeout,
  );

  static List<(String, int)> _addressesOf(Object? infos) => [
    if (infos case {'infos': final List<Object?> addresses})
      for (final address in addresses)
        if (address case {'ip': final String ip, 'port': final int port})
          (ip.replaceAll(RegExp(r'[\[\]]'), ''), port),
  ];

  Future<ServerHttp?> _firstReachable(List<(String, int)> addresses) {
    final found = Completer<ServerHttp?>();
    var pending = addresses.length;
    if (pending == 0) return Future.value();
    for (final (host, port) in addresses) {
      unawaited(
        _reach(host, port).then((result) {
          final http = result.http;
          pending--;
          if (http != null && !found.isCompleted) {
            found.complete(http);
          } else {
            http?.dio.close(force: true);
            if (pending == 0 && !found.isCompleted) found.complete(null);
          }
        }),
      );
    }
    return found.future;
  }

  // Plain HTTP first: the device's TLS certificate is self-signed and the
  // payload is encrypted end to end either way.
  Future<({ServerHttp? http, Duration? took, Exception? failure})> _reach(
    String host,
    int port,
  ) async {
    Exception? failure;
    for (final scheme in const ['http', 'https']) {
      final http = _directHttp(Uri(scheme: scheme, host: host, port: port));
      final watch = Stopwatch()..start();
      try {
        final pong = await _session.callDevice(
          http,
          _device.id,
          '/device/ping',
          const [],
          timeout: _probeTimeout,
        );
        if (pong == true) {
          return (http: http, took: watch.elapsed, failure: null);
        }
        failure = ProtocolError('Ping answered $pong');
      } on Exception catch (error) {
        failure = error;
      }
      http.dio.close(force: true);
    }
    return (http: null, took: null, failure: failure);
  }

  /// Tries every address the device offers for a direct connection and
  /// reports what each gave, without changing where calls go.
  Future<DirectConnectionReport> checkDirect() async {
    final infos = await _directConnectionInfos();
    final checks = await Future.wait([
      for (final (host, port) in _addressesOf(infos))
        _reach(host, port).then((result) {
          result.http?.dio.close(force: true);
          return DirectAddressCheck(
            host: host,
            port: port,
            reached: result.http == null
                ? null
                : Uri.parse(result.http!.dio.options.baseUrl),
            took: result.took,
            failure: result.failure,
          );
        }),
    ]);
    return DirectConnectionReport(
      mode: infos is Map ? '${infos['mode']}' : '',
      addresses: checks,
    );
  }

  void _dropDirect() {
    _direct?.dio.close(force: true);
    _direct = null;
    _nextProbe = DateTime.now().add(_probeInterval);
  }

  static ServerHttp _openDirect(Uri address) =>
      ServerHttp(baseUri: address, timeout: _probeTimeout)
        ..dio.httpClientAdapter = IOHttpClientAdapter(
          createHttpClient: () => HttpClient()
            ..idleTimeout = jdIdleTimeout
            // JDownloader generates its own certificate, which cannot be
            // pinned before the first call; accepting it exposes nothing
            // because every payload is AES-encrypted with the device key.
            ..badCertificateCallback = (_, _, _) => true,
        );
}
