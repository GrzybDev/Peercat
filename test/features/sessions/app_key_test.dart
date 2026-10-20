import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';
import 'package:peercat/features/sessions/client_factory.dart';

void main() {
  test('the app key names Peercat, its version and the system', () {
    expect(
      [
        for (final os in ['windows', 'linux', 'android'])
          myJDownloaderAppKey(version: '1.2.3', os: os),
      ],
      [
        'Peercat/1.2.3 (Windows)',
        'Peercat/1.2.3 (Linux)',
        'Peercat/1.2.3 (Android)',
      ],
    );
  });

  test("this build's key carries the version from pubspec.yaml", () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version: ([^+\s]+)',
      multiLine: true,
    ).firstMatch(pubspec)![1];

    expect(
      peercatAppKey,
      myJDownloaderAppKey(version: version!, os: Platform.operatingSystem),
    );
    // JDownloader treats its web interface's keys differently.
    expect(peercatAppKey, isNot(startsWith('myjd_webinterface')));
  });
}
