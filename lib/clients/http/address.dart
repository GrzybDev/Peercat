import 'dart:io';

import 'package:collection/collection.dart';

/// An address typed by the user, completed to the API's full address.
typedef ApiAddress = ({Uri uri, bool fromWebInterface});

/// Completes what the user typed for a Transmission daemon to its RPC
/// address: the default port and path, and the RPC path in place of the web
/// interface's.
///
/// [typed] a host, `host:port` or a URL; returns null when it is no address.
ApiAddress? transmissionAddress(String typed) {
  final uri = _parse(typed, defaultPort: 9091);
  if (uri == null) return null;
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.lastOrNull == 'rpc') return (uri: uri, fromWebInterface: false);
  final web = segments.lastOrNull == 'web';
  if (web) segments.removeLast();
  if (segments.isEmpty) segments.add('transmission');
  return (
    uri: uri.replace(pathSegments: [...segments, 'rpc']),
    fromWebInterface: web,
  );
}

/// Completes what the user typed for JDownloader's local API to its address.
///
/// [typed] a host, `host:port` or a URL; returns null when it is no address.
Uri? localApiAddress(String typed) =>
    _parse(typed, defaultPort: 3128)?.replace(path: '');

/// Where an address leads, as the server list shows it.
enum AddressRoute {
  /// A private address in the local network.
  lan,

  /// An address of a VPN such as Tailscale.
  vpn,

  /// An address on the internet.
  internet,
}

/// Tells where an address leads from its host.
///
/// [address] the address.
AddressRoute routeOf(Uri address) {
  final ip = InternetAddress.tryParse(address.host);
  if (ip == null) return address.host.endsWith('.ts.net') ? .vpn : .internet;
  final raw = ip.rawAddress;
  if (ip.type == InternetAddressType.IPv6) {
    // Tailscale hands out fd7a:115c:a1e0::/48, a part of the unique local
    // range fc00::/7.
    if (const ListEquality<int>().equals(raw.sublist(0, 6), _tailscale6)) {
      return .vpn;
    }
    return ip.isLoopback || ip.isLinkLocal || raw.first & 0xfe == 0xfc
        ? .lan
        : .internet;
  }
  final [a, b, ...] = raw;
  // 100.64.0.0/10 is the carrier-grade NAT range Tailscale hands out.
  if (a == 100 && b >= 64 && b < 128) return .vpn;
  final private =
      a == 10 ||
      a == 127 ||
      (a == 172 && b >= 16 && b < 32) ||
      (a == 192 && b == 168) ||
      (a == 169 && b == 254);
  return private ? .lan : .internet;
}

const _tailscale6 = [0xfd, 0x7a, 0x11, 0x5c, 0xa1, 0xe0];

Uri? _parse(String typed, {required int defaultPort}) {
  final text = typed.trim();
  if (text.isEmpty) return null;
  final withScheme = text.contains('://') ? text : 'http://$text';
  final uri = Uri.tryParse(withScheme);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  final explicitPort = RegExp(r'^[a-z]+://[^/]*:\d+').hasMatch(withScheme);
  // A typed scheme means the user knows the address, as behind a proxy.
  return explicitPort || text.contains('://')
      ? uri
      : uri.replace(port: defaultPort);
}
