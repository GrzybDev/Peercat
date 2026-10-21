import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/variant.dart';

void main() {
  test('the committed checkout is the FOSS build', () {
    final config = File('.dart_tool/package_config.json');
    expect(
      fossProblems(
        lock: File('pubspec.lock').readAsStringSync(),
        packageConfig: config.existsSync() ? config.readAsStringSync() : null,
        sources: {
          for (final file in Directory('lib').listSync(recursive: true))
            if (file is File && file.path.endsWith('.dart'))
              file.path.replaceAll(r'\', '/'): file.readAsStringSync(),
        },
      ),
      isEmpty,
    );
    expect(File('pubspec_overrides.yaml').existsSync(), isFalse);
  });

  test('a lock or package config with the ads SDK fails the check', () {
    final problems = fossProblems(
      lock: 'packages:\n  google_mobile_ads:\n    version: "9.1.0"\n',
      packageConfig:
          '{"packages": [{"name": "peercat_ads", '
          '"rootUri": "../packages/ads_admob"}]}',
      sources: const {},
    );

    expect(problems, [
      'pubspec.lock names google_mobile_ads',
      startsWith('.dart_tool/package_config.json names packages/ads_admob'),
    ]);
  });

  test('an ad placed outside the dashboard and the statistics fails the '
      'check', () {
    final problems = fossProblems(
      lock: '',
      packageConfig: null,
      sources: const {
        'lib/features/stats/stats_page.dart': 'AdSlot(placement: .stats)',
        'lib/features/transfers/transfers_page.dart':
            'AdSlot(placement: .dashboard)',
      },
    );

    expect(problems, [
      startsWith('lib/features/transfers/transfers_page.dart places an ad'),
    ]);
  });
}
