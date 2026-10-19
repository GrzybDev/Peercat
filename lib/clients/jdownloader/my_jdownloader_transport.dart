import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_transport.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';

/// Calls a device of a My.JDownloader account directly in the network when
/// the device can be reached that way, otherwise through the relay.
final class MyJDownloaderTransport implements JdTransport {
  /// Creates the transport.
  ///
  /// [session] the account's session.
  /// [deviceId] the device's id.
  /// [preferDirect] whether to look for a direct connection.
  /// [directHttp] opens a connection to one of the device's addresses; tests
  /// replace it.
  new(
    MyJDownloaderSession session,
    String deviceId, {
    required this.preferDirect,
    ServerHttp Function(Uri address)? directHttp,
  }) : _session = session,
       _deviceId = deviceId,
       _directHttp = directHttp ?? _openDirect;

  static const _probeTimeout = Duration(seconds: 4);
  static const _callTimeout = Duration(seconds: 20);
  static const _probeInterval = Duration(minutes: 5);

  final MyJDownloaderSession _session;
  final String _deviceId;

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
          _deviceId,
          path,
          params,
          timeout: timeout ?? _callTimeout,
          cancelToken: cancelToken,
        );
      } on Unreachable {
        _dropDirect();
        if (cancelToken?.isCancelled ?? false) rethrow;
        // Nothing reached the device, so the relay may safely try again.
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
      _deviceId,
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
      final infos = await _session.callDevice(
        _session.relay,
        _deviceId,
        '/device/getDirectConnectionInfos',
        const [],
        timeout: _probeTimeout,
      );
      final direct = await _firstReachable([
        if (infos case {'infos': final List<Object?> addresses})
          for (final address in addresses)
            if (address case {'ip': final String ip, 'port': final int port})
              (ip.replaceAll(RegExp(r'[\[\]]'), ''), port),
      ]);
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

  Future<ServerHttp?> _firstReachable(List<(String, int)> addresses) {
    final found = Completer<ServerHttp?>();
    var pending = addresses.length;
    if (pending == 0) return Future.value();
    for (final (host, port) in addresses) {
      unawaited(
        _reach(host, port).then((http) {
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
  Future<ServerHttp?> _reach(String host, int port) async {
    for (final scheme in const ['http', 'https']) {
      final http = _directHttp(Uri(scheme: scheme, host: host, port: port));
      try {
        final pong = await _session.callDevice(
          http,
          _deviceId,
          '/device/ping',
          const [],
          timeout: _probeTimeout,
        );
        if (pong == true) return http;
      } on Exception {
        // Not reachable this way.
      }
      http.dio.close(force: true);
    }
    return null;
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
            // JDownloader generates its own certificate, which cannot be
            // pinned before the first call; accepting it exposes nothing
            // because every payload is AES-encrypted with the device key.
            ..badCertificateCallback = (_, _, _) => true,
        );
}
