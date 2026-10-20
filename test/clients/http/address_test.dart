import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/http/address.dart';

void main() {
  test('completes what people type to the RPC address of Transmission', () {
    String? rpc(String typed) => transmissionAddress(typed)?.uri.toString();

    expect(rpc('homeserver'), 'http://homeserver:9091/transmission/rpc');
    expect(
      rpc('192.168.1.20:9091'),
      'http://192.168.1.20:9091/transmission/rpc',
    );
    expect(
      rpc(' 192.168.1.20:8080 '),
      'http://192.168.1.20:8080/transmission/rpc',
    );
    // A copied web interface address leads to the RPC path beside it.
    expect(
      transmissionAddress('https://seedbox.example.net/transmission/web/'),
      (
        uri: Uri.parse('https://seedbox.example.net/transmission/rpc'),
        fromWebInterface: true,
      ),
    );
    // A typed scheme keeps its port, as for a daemon behind a proxy.
    expect(
      rpc('https://example.net/torrents/transmission/rpc'),
      'https://example.net/torrents/transmission/rpc',
    );
    expect(rpc('http://nas/'), 'http://nas/transmission/rpc');
    expect(rpc(''), isNull);
    expect(rpc('ftp://nas'), isNull);
  });

  test('completes the address of JDownloader local API', () {
    expect(localApiAddress('127.0.0.1')?.toString(), 'http://127.0.0.1:3128');
    expect(localApiAddress('pc:3129/x')?.toString(), 'http://pc:3129');
  });

  test('tells the LAN, a VPN and the internet apart', () {
    AddressRoute route(String address) => routeOf(Uri.parse(address));

    expect(route('http://192.168.52.3:9091'), AddressRoute.lan);
    expect(route('http://10.0.0.5'), AddressRoute.lan);
    expect(route('http://172.20.1.1'), AddressRoute.lan);
    expect(route('http://100.91.38.5:9091'), AddressRoute.vpn);
    expect(route('http://nas.tail1a2b3c.ts.net'), AddressRoute.vpn);
    expect(route('https://seedbox.example.net'), AddressRoute.internet);
    expect(route('http://100.200.1.1'), AddressRoute.internet);
  });
}
