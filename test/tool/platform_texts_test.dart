import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/platform/desktop/linux_mime_types.dart';

import '../../tool/platform_texts.dart';

Map<String, Object?> _arb(String locale) =>
    jsonDecode(File('lib/l10n/app_$locale.arb').readAsStringSync())
        as Map<String, Object?>;

void main() {
  test('the Linux files and the store texts carry the texts of the ARB '
      'files, the short descriptions within the 80 characters of F-Droid', () {
    final files = platformFiles(
      {'en': _arb('en'), 'pl': _arb('pl')},
      buildNumber: pubspecBuildNumber(File('pubspec.yaml').readAsStringSync()),
    );

    for (final MapEntry(key: path, value: content) in files.entries) {
      expect(File(path).readAsStringSync(), content, reason: path);
      if (path.endsWith('short_description.txt')) {
        expect(content.trim().length, lessThanOrEqualTo(80), reason: path);
      }
    }
  });

  test('the texts are escaped, translations are marked, and the desktop '
      'entry opens every kind', () {
    Map<String, Object?> texts(String suffix) => {
      'appGenericName': 'Pilot$suffix',
      'appDescription': 'Sees <all> & C:\\ drives$suffix.',
      'appKeywords': 'cat;$suffix;',
      'appAbout': 'More & <more>$suffix',
      'appFeatures': '• Cats$suffix',
      'appPrivacy': 'Nothing$suffix',
      'whatsNew': 'First$suffix',
      'fileTypeContainer': 'Box <$suffix>',
    };

    final files = platformFiles({
      'xx': texts(' xx'),
      'en': texts(''),
    }, buildNumber: 7);
    final desktop = files['linux/packaging/dev.grzyb.peercat.desktop']!;
    final mime = files['linux/packaging/dev.grzyb.peercat.xml']!;
    final metainfo = files['linux/packaging/dev.grzyb.peercat.metainfo.xml']!;

    expect(
      desktop.split('\n'),
      containsAllInOrder([
        'GenericName=Pilot',
        'GenericName[xx]=Pilot xx',
        r'Comment=Sees <all> & C:\\ drives.',
        r'Comment[xx]=Sees <all> & C:\\ drives xx.',
        'Keywords=cat;;',
        'Keywords[xx]=cat; xx;',
        'MimeType=${linuxMimeTypes.values.map((type) => '$type;').join()}',
      ]),
    );
    expect(
      mime,
      contains(
        '  <mime-type type="application/x-crawljob">\n'
        '    <comment>Box &lt;&gt;</comment>\n'
        '    <comment xml:lang="xx">Box &lt; xx&gt;</comment>\n'
        '    <glob pattern="*.crawljob"/>\n',
      ),
    );
    expect(
      metainfo.split('\n'),
      containsAllInOrder([
        r'  <summary>Sees &lt;all&gt; &amp; C:\ drives</summary>',
        r'  <summary xml:lang="xx">Sees &lt;all&gt; &amp; C:\ drives xx</summary>',
        '    <p>More &amp; &lt;more&gt;</p>',
        '    <p xml:lang="xx">More &amp; &lt;more&gt; xx</p>',
      ]),
    );
    const store = 'fastlane/metadata/android/en-US';
    expect(
      files['$store/full_description.txt'],
      'More & <more>\n\n• Cats\n\nNothing\n',
    );
    expect(files['$store/changelogs/2007.txt'], 'First\n');
    expect(
      files.keys.where((path) => path.contains('changelogs')),
      hasLength(3),
      reason: 'one per ABI, and no store locale for xx',
    );
  });
}
