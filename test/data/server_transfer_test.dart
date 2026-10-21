import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_secrets.dart';
import 'package:peercat/data/server_transfer.dart';
import 'package:peercat/domain/server.dart';
import 'package:qr/qr.dart';

final _servers = [
  TransferredServer(
    profile: ServerProfile(
      id: 'nas',
      name: 'NAS',
      connection: TransmissionConnection(
        addresses: [
          Uri.parse('http://192.168.1.20:9091/transmission/rpc'),
          Uri.parse('https://nas.example.net/transmission/rpc'),
        ],
        username: 'peercat',
      ),
      pathMappings: const [PathMapping(remote: '/data', local: r'\nas\data')],
    ),
    password: 'zażółć gęślą jaźń',
  ),
  TransferredServer(
    profile: const ServerProfile(
      id: 'computer',
      name: 'Computer',
      color: .violet,
      connection: MyJDownloaderConnection(
        email: 'someone@example.org',
        deviceId: 'a1b2c3d4e5f6',
        deviceName: 'JDownloader@desk',
      ),
    ),
    myJDownloader: MyJDownloaderSecrets(
      email: 'someone@example.org',
      loginSecret: Uint8List.fromList(List.filled(32, 7)),
      deviceSecret: Uint8List.fromList(List.filled(32, 9)),
      sessionToken: 'f00dfeedf00dfeedf00dfeedf00dfeed',
      regainToken: 'beefcafebeefcafebeefcafebeefcafe',
      serverToken: Uint8List.fromList(List.filled(32, 3)),
    ),
  ),
  TransferredServer(
    profile: ServerProfile(
      id: 'box',
      name: 'Box',
      connection: JDownloaderLocalConnection(
        address: Uri.parse('http://192.168.1.30:3128'),
      ),
    ),
  ),
];

// The text with a header of version 1 that asks for other PBKDF2 rounds;
// the header's five bytes are the first eight Base32 letters.
String _withRounds(String text, int rounds) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const prefix = 'PEERCAT1:';
  final header = 1 << 32 | rounds;
  final letters = [
    for (var shift = 35; shift >= 0; shift -= 5) alphabet[header >> shift & 31],
  ].join();
  return '$prefix$letters${text.substring(prefix.length + 8)}';
}

void main() {
  test('carries servers, passwords and My.JDownloader secrets to a device '
      'that types the code, in a text one QR code holds', () {
    final code = ServerTransfer.newCode(Random(1));
    final text = ServerTransfer.encode(_servers, code, random: Random(2));

    expect(code, matches(RegExp(r'^[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$')));
    expect(ServerTransfer.isTransfer(text), isTrue);
    expect(text, matches(RegExp(r'^PEERCAT1:[A-Z2-7]+$')));
    final qr = QrCode(
      payload: QrPayload.fromString(text),
      errorCorrectLevel: .low,
    );
    expect(qr.typeNumber, lessThan(20), reason: 'easy to scan from a screen');

    final typed = '${code.toLowerCase().replaceAll('-', ' ')} ';
    final [nas, computer, box] = ServerTransfer.decode(text, typed);
    expect(nas.profile.name, 'NAS');
    expect(
      (nas.profile.connection as TransmissionConnection).addresses,
      hasLength(2),
    );
    expect(nas.profile.pathMappings, isEmpty, reason: 'paths of that computer');
    expect(nas.password, 'zażółć gęślą jaźń');
    expect(computer.profile.color, ServerColor.violet);
    expect(
      computer.myJDownloader!.toJson(),
      _servers[1].myJDownloader!.toJson(),
    );
    expect(box.password, isNull);
    expect(box.myJDownloader, isNull);
  });

  test('refuses another code and text that is no transfer', () {
    final text = ServerTransfer.encode(_servers, 'ABCD-EFGH', rounds: 1000);

    expect(
      () => ServerTransfer.decode(text, 'ABCD-EFGJ'),
      throwsA(isA<WrongTransferCode>()),
    );
    expect(ServerTransfer.decode(text, 'abcdefgh'), hasLength(3));
    expect(
      () => ServerTransfer.decode('magnet:?xt=urn:btih:abc', 'ABCD-EFGH'),
      throwsFormatException,
    );
    expect(
      () => ServerTransfer.decode('PEERCAT1:AAAA', 'ABCD-EFGH'),
      throwsFormatException,
    );
  });

  test('refuses a text that asks for no rounds or for far more than any '
      'sender uses', () {
    final text = ServerTransfer.encode(_servers, 'ABCD-EFGH', rounds: 1000);

    expect(text, _withRounds(text, 1000));
    for (final rounds in [0, 10 * ServerTransfer.iterations + 1]) {
      expect(
        () => ServerTransfer.decode(_withRounds(text, rounds), 'ABCD-EFGH'),
        throwsFormatException,
        reason: '$rounds rounds',
      );
    }
  });

  test('moves a server without the addresses of this device itself, which '
      'would lead the other device to itself', () {
    ServerProfile transmission(List<String> addresses) => ServerProfile(
      id: 'desk',
      name: 'Desk',
      connection: TransmissionConnection(
        addresses: [for (final address in addresses) Uri.parse(address)],
        username: 'peercat',
        pinnedCertificate: 'ab:cd',
      ),
    );
    ServerProfile local(String address) => ServerProfile(
      id: 'jd',
      name: 'JDownloader',
      connection: JDownloaderLocalConnection(address: Uri.parse(address)),
    );

    expect(
      ServerTransfer.forAnotherDevice(
        transmission([
          'http://localhost:9091/transmission/rpc',
          'http://192.168.1.10:9091/transmission/rpc',
          'http://[::1]:9091/transmission/rpc',
        ]),
      ),
      transmission(['http://192.168.1.10:9091/transmission/rpc']),
    );
    expect(
      ServerTransfer.forAnotherDevice(
        transmission(['http://127.0.0.1:9091/transmission/rpc']),
      ),
      isNull,
    );
    expect(
      ServerTransfer.forAnotherDevice(local('http://127.0.0.1:3128')),
      isNull,
    );
    expect(
      ServerTransfer.forAnotherDevice(local('http://192.168.1.30:3128')),
      local('http://192.168.1.30:3128'),
    );
    expect(
      ServerTransfer.forAnotherDevice(_servers[1].profile),
      _servers[1].profile,
    );
  });
}
