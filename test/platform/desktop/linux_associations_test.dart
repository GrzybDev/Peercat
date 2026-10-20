import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:peercat/platform/desktop/associations.dart';
import 'package:peercat/platform/desktop/linux_associations.dart';
import 'package:peercat/platform/desktop/linux_mime_types.dart';

const _template = '''
[Desktop Entry]
Type=Application
Name=Peercat
TryExec=peercat
Exec=peercat %U
Icon=dev.grzyb.peercat
MimeType=x-scheme-handler/magnet;application/x-bittorrent;
''';

const AssociationTexts _texts = (
  description: 'Downloads',
  magnetName: 'Magnet link',
  torrentName: 'Torrent',
  containerName: 'Link container',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/system');
  late Directory root;
  late String bundle;
  late String dataHome;

  setUp(() {
    root = Directory.systemTemp.createTempSync('peercat_associations');
    bundle = p.join(root.path, 'bundle');
    dataHome = p.join(root.path, 'data');
    void put(String path, List<int> bytes) => (File(
      p.join(bundle, 'share', path),
    )..createSync(recursive: true)).writeAsBytesSync(bytes);
    put('applications/dev.grzyb.peercat.desktop', _template.codeUnits);
    put('mime/packages/dev.grzyb.peercat.xml', '<mime-info/>'.codeUnits);
    put('icons/hicolor/256x256/apps/dev.grzyb.peercat.png', [1, 2, 3]);
  });

  tearDown(() => root.deleteSync(recursive: true));

  LinuxAssociations associations(String executable) => LinuxAssociations(
    executable: executable,
    bundle: bundle,
    dataHome: dataHome,
    channel: channel,
  );

  test(
    'the desktop file runs the executable, quoted, for the chosen types',
    () {
      final file = LinuxAssociations.desktopFile(
        template: _template,
        executable: r'/home/example/Apps/Peer "cat" $1 100%.AppImage',
        mimeTypes: ['x-scheme-handler/magnet'],
      );

      expect(
        file.split('\n'),
        containsAllInOrder([
          r'TryExec=/home/example/Apps/Peer "cat" $1 100%.AppImage',
          r'Exec="/home/example/Apps/Peer \"cat\" \$1 100%%.AppImage" %U',
          'Icon=dev.grzyb.peercat',
          'MimeType=x-scheme-handler/magnet;',
        ]),
      );
    },
  );

  test('registers the desktop file, the MIME types and the icon for the '
      'user, and follows the chosen kinds', () async {
    const chosen =
        'x-scheme-handler/magnet;application/x-bittorrent;application/x-dlc;';
    final applications = File(
      p.join(dataHome, 'applications', 'dev.grzyb.peercat.desktop'),
    );

    await associations('/opt/peercat/peercat').sync(
      targets: {'magnet', '.torrent', '.dlc'},
      known: linuxMimeTypes.keys.toSet(),
      texts: _texts,
    );

    expect(
      applications.readAsLinesSync(),
      containsAll(['Exec="/opt/peercat/peercat" %U', 'MimeType=$chosen']),
    );
    expect(
      File(p.join(dataHome, 'mime', 'packages', 'dev.grzyb.peercat.xml'))
          .readAsStringSync(),
      '<mime-info/>',
    );
    expect(
      File(p.join(dataHome, 'icons/hicolor/256x256/apps/dev.grzyb.peercat.png'))
          .readAsBytesSync(),
      [1, 2, 3],
    );

    await associations('/opt/peercat/peercat').sync(
      targets: {'.torrent'},
      known: linuxMimeTypes.keys.toSet(),
      texts: _texts,
    );

    expect(
      applications.readAsLinesSync(),
      contains('MimeType=application/x-bittorrent;'),
    );
  });

  test('tells whether Peercat or another program opens a type', () async {
    final defaults = <String, Object?>{
      'x-scheme-handler/magnet': {
        'id': 'dev.grzyb.peercat.desktop',
        'name': 'Peercat',
      },
      'application/x-bittorrent': {
        'id': 'transmission-gtk.desktop',
        'name': 'Transmission',
      },
      'application/x-dlc': null,
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final types = call.arguments as List<Object?>;
          return {for (final type in types) type: defaults[type]};
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final linux = associations('/opt/peercat/peercat');

    expect(await linux.defaultFor('magnet'), (peercat: true, other: null));
    expect(await linux.defaultFor('.torrent'), (
      peercat: false,
      other: 'Transmission',
    ));
    expect(await linux.defaultFor('.dlc'), (peercat: false, other: null));
    expect(await linux.defaultFor('.zip'), (peercat: false, other: null));
  });
}
