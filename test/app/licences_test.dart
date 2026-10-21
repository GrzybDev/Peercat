import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/app/licences.dart';

const _json = 'JSON for Modern C++ (in flutter_secure_storage_linux)';

Future<Map<String, String>> _registered(TargetPlatform platform) async {
  LicenseRegistry.reset();
  debugDefaultTargetPlatformOverride = platform;
  registerLicences();
  return {
    await for (final entry in LicenseRegistry.licenses)
      entry.packages.single: entry.paragraphs.map((p) => p.text).join(' '),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    LicenseRegistry.reset();
    debugDefaultTargetPlatformOverride = null;
  });

  test('lists for each build what the bundled THIRD-PARTY-NOTICES.md says it '
      'carries, with the texts each component refers to', () async {
    final windows = await _registered(.windows);
    expect(windows.keys, contains('Archivo'));
    expect(windows.keys, isNot(anyOf(contains('AndroidX'), contains(_json))));
    expect(
      windows['Archivo'],
      allOf(
        contains('assets/fonts/archivo/Archivo-Variable.ttf'),
        contains('SIL OPEN FONT LICENSE'),
      ),
    );

    final linux = await _registered(.linux);
    expect(linux[_json], contains('Permission is hereby granted, free of'));

    final android = await _registered(.android);
    expect(android.keys, isNot(contains(_json)));
    expect(
      android['Protocol Buffers (in AndroidX DataStore)'],
      contains('Redistribution and use in source and binary forms'),
    );
    expect(
      android['desugar_jdk_libs'],
      allOf(
        contains('github.com/google/desugar_jdk_libs'),
        contains('"CLASSPATH" EXCEPTION'),
      ),
    );
  });
}
