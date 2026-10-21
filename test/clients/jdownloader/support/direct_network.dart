import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../http/connection_failures.dart';

/// The network between Peercat and the addresses a device offers for a
/// direct connection: passes requests to the device only at the origins
/// currently reachable, lets those that are slow time out, and closes the
/// connection under one request to a broken origin for each time it is
/// listed.
final class DirectNetwork implements HttpClientAdapter {
  /// Creates the network.
  ///
  /// [_device] answers in place of the device.
  /// [_reachable] the origins that answer.
  /// [_slow] the origins whose answers time out.
  /// [_broken] the origins that close the connection under a request, once
  /// for each time they are listed.
  new(
    this._device, {
    required this._reachable,
    this._slow = _none,
    this._broken = _unbroken,
  });

  static Set<String> _none() => const {};
  static List<String> _unbroken() => [];

  final HttpClientAdapter _device;
  final Set<String> Function() _reachable;
  final Set<String> Function() _slow;
  final List<String> Function() _broken;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (!_reachable().contains(options.uri.origin)) {
      throw refusedConnection(options);
    }
    if (_slow().contains(options.uri.origin)) {
      throw DioException.receiveTimeout(
        timeout: options.receiveTimeout!,
        requestOptions: options,
      );
    }
    if (_broken().remove(options.uri.origin)) throw closedConnection(options);
    return _device.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}
