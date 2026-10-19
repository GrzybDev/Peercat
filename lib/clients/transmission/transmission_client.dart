import 'package:dio/dio.dart';
import 'package:meta/meta.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/transmission/transmission_rpc.dart';
import 'package:peercat/domain/server.dart';

/// A Transmission daemon, version 3.00 or newer, in either RPC dialect.
///
/// [connect] tries the addresses in order; the first that answers carries
/// every later request.
final class TransmissionClient {
  /// Creates the client; [connect] must succeed before anything else.
  ///
  /// [serverId] the id of the server profile.
  /// [_connection] how to reach the daemon.
  /// [_password] the password for HTTP authentication, if any.
  /// [_adapter] replaces the HTTP transport, for tests.
  new({
    required this.serverId,
    required this._connection,
    this._password,
    @visibleForTesting this._adapter,
  });

  // Semantic RPC versions as major * 10^6 + minor * 10^3 + patch.
  static const _v300 = 5002000;

  static const _sessionFields = [
    'download_dir',
    'speed_limit_down',
    'speed_limit_down_enabled',
    'speed_limit_up',
    'speed_limit_up_enabled',
    'alt_speed_enabled',
    'alt_speed_down',
    'alt_speed_up',
    'units',
  ];

  /// The id of the server profile.
  final String serverId;

  final TransmissionConnection _connection;
  final String? _password;
  final HttpClientAdapter? _adapter;

  TransmissionRpc? _connected;

  /// Connects, detects the daemon's version and what it supports.
  Future<ServerInfo> connect() async {
    await close();
    ClientFailure failure = const Unreachable('No address');
    for (final address in _connection.addresses) {
      final http = ServerHttp(
        baseUri: address,
        username: _connection.username,
        password: _password,
        pinnedCertificate: _connection.pinnedCertificate,
      );
      if (_adapter case final adapter?) http.dio.httpClientAdapter = adapter;
      final rpc = TransmissionRpc(http);
      try {
        return _start(rpc, await rpc.negotiate(_sessionFields), address);
      } on ClientFailure catch (error) {
        rpc.close();
        if (error is! Unreachable && error is! TimedOut) rethrow;
        failure = error;
      }
    }
    throw failure;
  }

  /// Ends the connection and releases its resources.
  Future<void> close() async {
    _connected?.close();
    _connected = null;
  }

  ServerInfo _start(
    TransmissionRpc rpc,
    Map<String, Object?> session,
    Uri address,
  ) {
    final version = _versionOf(session);
    if (version < _v300) {
      throw ServerError(
        'Transmission ${session['version']} is older than 3.00',
      );
    }
    _connected = rpc;
    return ServerInfo(
      kind: .transmission,
      version: '${session['version']}',
      capabilities: const {},
      route: '$address',
    );
  }

  // 3.00 reports no semantic version; its RPC version 16 is 5.2.0.
  static int _versionOf(Map<String, Object?> session) {
    final semver = session['rpc_version_semver'];
    if (semver is! String) return session['rpc_version'] == 16 ? _v300 : 0;
    final parts = [for (final part in semver.split('.')) int.tryParse(part)];
    if (parts.length != 3 || parts.contains(null)) return 0;
    return parts[0]! * 1000000 + parts[1]! * 1000 + parts[2]!;
  }
}
