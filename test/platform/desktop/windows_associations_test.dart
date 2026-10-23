import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/platform/desktop/windows_associations.dart';

void main() {
  test(
    'opens the default apps settings through the shell, not Explorer',
    () async {
      Uri? launched;
      final associations = WindowsAssociations(
        r'C:\Peercat\peercat.exe',
        launch: (uri) async {
          launched = uri;
          return true;
        },
      );

      await associations.openSystemSettings();

      expect(
        launched.toString(),
        'ms-settings:defaultapps?registeredAppUser=Peercat',
      );
    },
  );

  test(
    'tells Peercat as the default when Windows opens the target with it, '
    'also without a saved choice, and names another program otherwise',
    () async {
      final opened = {
        '.torrent': ('Peercat.Torrent', 'Peercat'),
        '.dlc': ('Example.Container', 'Container Tool'),
        '.nzb': ('Example.Nzb', null),
      };
      final associations = WindowsAssociations(
        r'C:\Peercat\peercat.exe',
        associated: (target, {name = false}) {
          final program = opened[target];
          return name ? program?.$2 : program?.$1;
        },
      );

      expect(await associations.defaultFor('.torrent'), (
        peercat: true,
        other: null,
      ));
      expect(await associations.defaultFor('.dlc'), (
        peercat: false,
        other: 'Container Tool',
      ));
      expect(await associations.defaultFor('.nzb'), (
        peercat: false,
        other: 'Example.Nzb',
      ));
      expect(await associations.defaultFor('magnet'), (
        peercat: false,
        other: null,
      ));
    },
  );

  test('asks Windows for the program it opens a type with, which it knows also '
      'without a saved choice', () {
    expect(associated('.exe'), 'exefile');
    expect(associated('.peercat-nothing-opens-this'), isNull);
  }, skip: Platform.isWindows ? false : 'Needs Windows');
}
