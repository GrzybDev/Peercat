import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/domain/intake_item.dart';

void main() {
  group('IntakeItem.parseAll', () {
    test('recognises what Windows passes for a magnet link and files', () {
      final items = IntakeItem.parseAll([
        '--minimized',
        'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=x',
        r'C:\Users\Example\Downloads\Some Linux.Release.TORRENT',
        r'D:\Downloads\links.dlc',
        '/home/example/podcasts.NZB',
        r'C:\Users\Example\notes.txt',
        r'C:\Folder.With.Dots\no-extension',
      ]);

      expect(items, hasLength(4));
      expect(items[0], isA<MagnetLink>());
      expect(
        (items[1] as TorrentFile).path,
        r'C:\Users\Example\Downloads\Some Linux.Release.TORRENT',
      );
      expect((items[2] as ContainerFile).type, ContainerType.dlc);
      expect((items[3] as ContainerFile).type, ContainerType.nzb);
    });

    test('accepts the magnet scheme in any letter case', () {
      final item = IntakeItem.parse('MAGNET:?xt=urn:btih:abc');

      expect(item, isA<MagnetLink>());
    });

    test('recognises every JDownloader container format', () {
      for (final type in ContainerType.values) {
        final item = IntakeItem.parse('/tmp/list.${type.name}');

        expect((item! as ContainerFile).type, type);
      }
    });
  });

  test('every container format belongs to a kind the system hands over', () {
    final extensions = {for (final kind in IntakeKind.values) ...kind.targets};
    for (final type in ContainerType.values) {
      expect(extensions, contains('.${type.name}'), reason: type.name);
    }
    expect(IntakeKind.magnet.targets, ['magnet']);
  });
}
