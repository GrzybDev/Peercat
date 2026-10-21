import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/lan_search.dart';
import 'package:peercat/domain/server.dart';

/// Answers on loopback as one program would.
Future<HttpServer> _serve(void Function(HttpRequest request) answer) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    answer(request);
    await request.response.close();
  });
  addTearDown(() => server.close(force: true));
  return server;
}

final class _Address extends Fake implements InterfaceAddress {
  new(String text, this.prefixLength) : _address = InternetAddress(text);

  final InternetAddress _address;

  @override
  final int prefixLength;

  @override
  InternetAddressType get type => _address.type;

  @override
  Uint8List get rawAddress => _address.rawAddress;
}

final class _Interface extends Fake implements NetworkInterface {
  new(this.name, this.addresses);

  @override
  final String name;

  @override
  final List<InterfaceAddress> addresses;
}

void main() {
  test('searches the private IPv4 networks of real adapters, at most the '
      '254 hosts around this device', () {
    final networks = LanSearch.networksOf([
      _Interface('wlan0', [
        _Address('192.168.1.23', 24),
        _Address('fe80::1', 64),
      ]),
      _Interface('Ethernet', [
        _Address('10.0.0.5', 8),
        _Address('192.168.1.40', 24),
      ]),
      _Interface('vEthernet (WSL)', [_Address('172.29.80.1', 20)]),
      _Interface('docker0', [_Address('172.17.0.1', 16)]),
      _Interface('tun0', [_Address('10.8.0.2', 24)]),
      // Mobile data, whose carriers often hand out private addresses.
      _Interface('rmnet_data0', [_Address('10.165.23.7', 30)]),
      _Interface('ccmni1', [_Address('10.44.0.9', 8)]),
      _Interface('ztc3q6qg2f', [_Address('10.147.17.4', 24)]),
      _Interface('lxdbr0', [_Address('10.127.0.1', 24)]),
      _Interface('podman0', [_Address('10.88.0.1', 16)]),
      _Interface('cni0', [_Address('10.244.0.1', 24)]),
      _Interface('flannel.1', [_Address('10.244.0.0', 32)]),
      _Interface('eth1', [
        _Address('172.20.4.9', 28),
        _Address('8.8.8.8', 24),
        _Address('127.0.0.1', 8),
      ]),
    ]);

    expect(networks.keys, ['192.168.1.0/24', '10.0.0.0/24', '172.20.4.0/28']);
    expect(networks['192.168.1.0/24'], hasLength(253));
    expect(networks['192.168.1.0/24'], isNot(contains('192.168.1.23')));
    expect(networks['192.168.1.0/24']!.last, '192.168.1.254');
    expect(networks['172.20.4.0/28'], [
      for (var host = 1; host < 15; host++)
        if (host != 9) '172.20.4.$host',
    ]);
  });

  test('tells Transmission by its session id, its password realm or its '
      'allow list, and JDownloader by its version', () async {
    Future<List<FoundServer>> search(
      HttpServer transmission, [
      HttpServer? jdownloader,
    ]) => LanSearch(
      transmissionPort: transmission.port,
      jdownloaderPort: jdownloader?.port ?? 1,
    ).search(['127.0.0.1']).toList();

    final open = await _serve(
      (request) => request.response
        ..statusCode = HttpStatus.conflict
        ..headers.set('X-Transmission-Session-Id', 'abc'),
    );
    final locked = await _serve(
      (request) => request.response
        ..statusCode = HttpStatus.unauthorized
        ..headers.set('WWW-Authenticate', 'Basic realm="Transmission"'),
    );
    final refusing = await _serve(
      (request) => request.response
        ..statusCode = HttpStatus.forbidden
        ..write(
          "<p>If you're editing settings.json, see the 'rpc-whitelist' and "
          "'rpc-whitelist-enabled' entries.</p>",
        ),
    );
    final other = await _serve(
      (request) => request.response.statusCode = HttpStatus.unauthorized,
    );
    final jdownloader = await _serve(
      (request) => request.response.write(
        request.uri.path == '/jd/version' ? '{"data":48637}' : '{}',
      ),
    );

    final [found] = await search(open);
    expect(found.kind, ClientKind.transmission);
    expect(found.needsPassword, isFalse);
    expect(
      '${found.address}',
      'http://127.0.0.1:${open.port}/transmission/rpc',
    );
    expect((await search(locked)).single.needsPassword, isTrue);
    expect((await search(refusing)).single.refusesThisDevice, isTrue);
    final both = await search(other, jdownloader);
    expect(both.single.kind, ClientKind.jdownloader);
    expect('${both.single.address}', 'http://127.0.0.1:${jdownloader.port}');
  });

  test('reads a header that comes more than once without losing the host '
      'or its other program', () async {
    Future<HttpServer> asking(List<String> realms) => _serve(
      (request) => request.response
        ..statusCode = HttpStatus.unauthorized
        ..headers.noFolding(HttpHeaders.wwwAuthenticateHeader)
        ..headers.add(HttpHeaders.wwwAuthenticateHeader, realms),
    );
    final windows = await asking(['Negotiate', 'NTLM']);
    final transmission = await asking([
      'Digest realm="proxy"',
      'Basic realm="Transmission"',
    ]);
    final jdownloader = await _serve(
      (request) => request.response.write('{"data":48637}'),
    );
    final done = <int>[];

    final besideWindows = await LanSearch(
      transmissionPort: windows.port,
      jdownloaderPort: jdownloader.port,
    ).search(['127.0.0.1'], onProgress: done.add).toList();
    expect(besideWindows.single.kind, ClientKind.jdownloader);
    expect(done, [1]);
    final locked = await LanSearch(
      transmissionPort: transmission.port,
      jdownloaderPort: 1,
    ).search(['127.0.0.1']).toList();
    expect(locked.single.needsPassword, isTrue);
  });

  test('counts the hosts that do not answer', () async {
    final done = <int>[];
    final search = LanSearch(
      transmissionPort: 1,
      jdownloaderPort: 2,
      parallel: 2,
    );
    final found = await search.search([
      '127.0.0.1',
      '127.0.0.2',
      '127.0.0.3',
    ], onProgress: done.add).toList();

    expect(found, isEmpty);
    expect(done, [1, 2, 3]);
  });
}
