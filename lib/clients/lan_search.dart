import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:peercat/domain/server.dart';

/// A server found on the local network.
final class FoundServer {
  /// Creates the finding.
  ///
  /// [kind] the program.
  /// [address] the address that reaches it, as a server profile takes it.
  /// [needsPassword] whether it asks for a user name and password.
  /// [refusesThisDevice] whether its allow list leaves this device out.
  const new({
    required this.kind,
    required this.address,
    this.needsPassword = false,
    this.refusesThisDevice = false,
  });

  /// The program.
  final ClientKind kind;

  /// The address that reaches it, as a server profile takes it.
  final Uri address;

  /// Whether it asks for a user name and password.
  final bool needsPassword;

  /// Whether its allow list leaves this device out.
  final bool refusesThisDevice;
}

/// Looks for Transmission daemons and JDownloader's local API on the hosts
/// of the local networks, on their default ports.
class LanSearch {
  /// Creates the search.
  ///
  /// [transmissionPort] the port Transmission answers on.
  /// [jdownloaderPort] the port of JDownloader's local API.
  /// [timeout] how long one host may take to answer.
  /// [parallel] how many hosts are asked at once.
  new({
    this.transmissionPort = 9091,
    this.jdownloaderPort = 3128,
    this.timeout = const Duration(milliseconds: 600),
    this.parallel = 96,
  });

  /// The port Transmission answers on.
  final int transmissionPort;

  /// The port of JDownloader's local API.
  final int jdownloaderPort;

  /// How long one host may take to answer.
  final Duration timeout;

  /// How many hosts are asked at once.
  final int parallel;

  // Adapters of virtual machines, containers, VPNs and a phone's mobile data
  // lead to networks without the user's servers, and each one costs seconds
  // to search; carriers would see that search as a port scan.
  static final _virtual = RegExp(
    'docker|^br-|virbr|veth|vethernet|vmware|virtualbox|vbox|wsl|hyper-v|'
    'lxcbr|lxdbr|incusbr|podman|^cni|flannel|'
    '^tun|^tap|^utun|zerotier|^zt|tailscale|wireguard|^wg|'
    '^rmnet|^ccmni|^seth|^sipa|^pdp',
    caseSensitive: false,
  );

  /// Returns the private IPv4 networks of the interfaces, each with the
  /// hosts to ask besides this device.
  ///
  /// [interfaces] the device's network interfaces.
  static Map<String, List<String>> networksOf(
    List<NetworkInterface> interfaces,
  ) {
    final networks = <String, List<String>>{};
    for (final interface in interfaces) {
      if (_virtual.hasMatch(interface.name)) continue;
      for (final address in interface.addresses) {
        if (address.type != InternetAddressType.IPv4 || !_isPrivate(address)) {
          continue;
        }
        // In a larger network only the hosts around this device are asked:
        // a whole /16 would take minutes.
        final prefix = max(address.prefixLength, 24);
        final own = address.rawAddress.fold(0, (n, byte) => n << 8 | byte);
        final size = 1 << (32 - prefix);
        final first = own & ~(size - 1);
        networks['${_text(first)}/$prefix'] ??= [
          for (var host = first + 1; host < first + size - 1; host++)
            if (host != own) _text(host),
        ];
      }
    }
    return networks;
  }

  /// Returns the private networks of this device, as [networksOf] reads
  /// them.
  Future<Map<String, List<String>>> networks() async =>
      networksOf(await NetworkInterface.list());

  /// Asks each host for both programs.
  ///
  /// [hosts] the hosts' IPv4 addresses.
  /// [onProgress] hears how many of them have answered or timed out.
  Stream<FoundServer> search(
    List<String> hosts, {
    void Function(int done)? onProgress,
  }) {
    final http = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = Duration.zero
      ..userAgent = null;
    late final StreamController<FoundServer> found;
    var cancelled = false;
    var next = 0;
    var done = 0;
    Future<void> worker() async {
      while (!cancelled && next < hosts.length) {
        final host = hosts[next++];
        final results = await Future.wait([
          _transmission(http, host),
          _jdownloader(http, host),
        ]);
        if (cancelled) return;
        for (final server in results) {
          if (server != null) found.add(server);
        }
        onProgress?.call(++done);
      }
    }

    found = StreamController(
      onListen: () => unawaited(
        Future.wait([for (var i = 0; i < parallel; i++) worker()])
            .whenComplete(() async {
              http.close(force: true);
              await found.close();
            }),
      ),
      onCancel: () {
        cancelled = true;
        http.close(force: true);
      },
    );
    return found.stream;
  }

  Future<FoundServer?> _transmission(HttpClient http, String host) async {
    final address = Uri(
      scheme: 'http',
      host: host,
      port: transmissionPort,
      path: '/transmission/rpc',
    );
    final answer = await _get(http, address);
    if (answer == null) return null;
    final (status, headers, _) = answer;
    // Any service can send a header more than once, which value() refuses.
    final realms = headers[HttpHeaders.wwwAuthenticateHeader] ?? const [];
    return switch (status) {
      HttpStatus.conflict when headers['x-transmission-session-id'] != null =>
        FoundServer(kind: .transmission, address: address),
      HttpStatus.unauthorized
          when realms.any((realm) => realm.contains('Transmission')) =>
        FoundServer(kind: .transmission, address: address, needsPassword: true),
      // The allow list answers before anything else, and names itself.
      HttpStatus.forbidden when answer.$3.contains('rpc-whitelist') =>
        FoundServer(
          kind: .transmission,
          address: address,
          refusesThisDevice: true,
        ),
      _ => null,
    };
  }

  Future<FoundServer?> _jdownloader(HttpClient http, String host) async {
    final address = Uri(scheme: 'http', host: host, port: jdownloaderPort);
    final answer = await _get(http, address.replace(path: '/jd/version'));
    if (answer == null || answer.$1 != HttpStatus.ok) return null;
    final json = _jsonOf(answer.$3);
    return json?['data'] is int
        ? FoundServer(kind: .jdownloader, address: address)
        : null;
  }

  // A host that is not there, or a port that is closed, ends in null.
  Future<(int, HttpHeaders, String)?> _get(HttpClient http, Uri url) async {
    try {
      final request = await http.getUrl(url);
      request.followRedirects = false;
      final response = await request.close().timeout(timeout);
      // The first chunks hold every answer looked for; another service on
      // the port may stream without end.
      final body = await response
          .transform(utf8.decoder)
          .take(4)
          .join()
          .timeout(timeout);
      return (response.statusCode, response.headers, body);
    } on Exception {
      return null;
    }
  }

  static Map<String, Object?>? _jsonOf(String text) {
    try {
      final json = jsonDecode(text);
      return json is Map<String, Object?> ? json : null;
    } on FormatException {
      return null;
    }
  }

  static String _text(int address) =>
      [for (var shift = 24; shift >= 0; shift -= 8) address >> shift & 0xff]
          .join('.');

  static bool _isPrivate(InternetAddress address) {
    final [a, b, ...] = address.rawAddress;
    return a == 10 || (a == 172 && b >= 16 && b < 32) || (a == 192 && b == 168);
  }
}
