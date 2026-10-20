import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/domain/local_paths.dart';
import 'package:peercat/domain/server.dart';

import '../features/sessions/fake_client.dart';

ServerProfile _transmission(
  String address, {
  List<PathMapping> mappings = const [],
}) => ServerProfile(
  id: 'nas',
  name: 'NAS',
  connection: TransmissionConnection(addresses: [Uri.parse(address)]),
  pathMappings: mappings,
);

void main() {
  final nas = _transmission(
    'http://192.168.1.20:9091/transmission/rpc',
    mappings: const [
      PathMapping(remote: '/mnt/data', local: r'\\NAS\data'),
      PathMapping(remote: '/mnt/data/downloads', local: r'Z:\'),
      PathMapping(remote: '/media/usb/', local: r'U:\usb\'),
    ],
  );

  String? windows(ServerProfile server, String path) =>
      localPathOf(server, path, separator: r'\');

  test('maps through the first mapping whose folder holds the path', () {
    expect(
      windows(nas, '/mnt/data/downloads/Whisker OS 26.04'),
      r'\\NAS\data\downloads\Whisker OS 26.04',
      reason: 'the first mapping wins over the longer second one',
    );
    expect(windows(nas, '/mnt/data'), r'\\NAS\data');
    expect(
      windows(nas, '/media/usb/films/Zażółć.mkv'),
      r'U:\usb\films\Zażółć.mkv',
    );
    expect(windows(nas, '/mnt/database/x'), isNull, reason: 'a whole folder');
    expect(windows(nas, '/srv/other'), isNull);
  });

  test('compares the Windows folders of a server without case', () {
    final box = _transmission(
      'http://192.168.1.30:9091/transmission/rpc',
      mappings: const [PathMapping(remote: r'D:\Downloads', local: r'E:\Box')],
    );

    expect(windows(box, r'd:\downloads\Film (2026)'), r'E:\Box\Film (2026)');
    expect(windows(box, 'D:/Downloads/a/b'), r'E:\Box\a\b');
  });

  test('a server on this computer needs no mapping', () {
    final here = _transmission('http://127.0.0.1:9091/transmission/rpc');

    expect(
      windows(here, r'C:\Users\Example\Downloads'),
      r'C:\Users\Example\Downloads',
    );
    expect(runsHere(nas), isFalse);
    expect(
      runsHere(
        ServerProfile(
          id: 'jd',
          name: 'JD',
          connection: JDownloaderLocalConnection(
            address: Uri.parse('http://localhost:3128'),
          ),
        ),
      ),
      isTrue,
    );
  });

  test("finds a torrent's file or folder inside its download folder", () {
    expect(
      localTargetOf(
        nas,
        torrent('a', name: 'Whisker OS 26.04', savePath: '/media/usb/iso'),
        separator: r'\',
      ),
      r'U:\usb\iso\Whisker OS 26.04',
    );
    expect(
      localTargetOf(nas, torrent('b', savePath: '/srv'), separator: '/'),
      isNull,
    );
  });
}
