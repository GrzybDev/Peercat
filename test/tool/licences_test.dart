import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/app/third_party_notices.dart';

import '../../tool/licences.dart';

void main() {
  test('tells the licence families apart, also an MPL that names the GPL '
      'and a GPL with the Classpath exception', () {
    expect(
      licenceOf('Permission is hereby granted, free of charge, to any'),
      Licence.permissive,
    );
    expect(
      licenceOf('Redistribution and use in source and binary\n  forms'),
      Licence.permissive,
    );
    expect(
      licenceOf('Apache License\nVersion 2.0, January 2004'),
      Licence.permissive,
    );
    expect(
      licenceOf(
        'Mozilla Public License Version 2.0\n...\n"Secondary License" '
        'means either the GNU General Public License, Version 2.0',
      ),
      Licence.weakCopyleft,
    );
    expect(
      licenceOf('GNU LESSER GENERAL PUBLIC LICENSE\nVersion 3'),
      Licence.weakCopyleft,
    );
    expect(
      licenceOf('GNU GENERAL PUBLIC LICENSE\nVersion 3, 29 June 2007'),
      Licence.strongCopyleft,
    );
    expect(
      licenceOf('GNU AFFERO GENERAL PUBLIC LICENSE\nVersion 3'),
      Licence.strongCopyleft,
    );
    expect(
      licenceOf(
        'GNU General Public License, version 2, with the Classpath '
        'Exception',
      ),
      Licence.weakCopyleft,
    );
    expect(licenceOf('All rights reserved.'), isNull);
  });

  test('reads the libraries of a Gradle dependency report', () {
    const report = r'''
fossReleaseRuntimeClasspath - Runtime classpath of 'fossRelease'.
+--- androidx.work:work-runtime:2.11.2
|    +--- androidx.annotation:annotation-experimental:1.4.1
|    \--- org.jetbrains.kotlin:kotlin-stdlib:2.1.21 -> 2.2.10 (*)
\--- com.android.tools:desugar_jdk_libs:2.1.5
''';

    expect(mavenLibraries(report), {
      'androidx.work:work-runtime',
      'androidx.annotation:annotation-experimental',
      'org.jetbrains.kotlin:kotlin-stdlib',
      'com.android.tools:desugar_jdk_libs',
    });
  });

  test('the FOSS build refuses the Play libraries, both builds refuse GPL '
      'packages, unknown licences and Maven libraries that '
      'THIRD-PARTY-NOTICES.md does not name', () {
    final noticed = noticedLibraries(
      readNotices(File('THIRD-PARTY-NOTICES.md').readAsStringSync()),
    );
    final packages = {
      'dio': 'Permission is hereby granted, free of charge',
      'dbus': 'Mozilla Public License Version 2.0',
      'copyleft_widget': 'GNU GENERAL PUBLIC LICENSE\nVersion 3',
      'mystery': null,
    };
    final maven = {
      'androidx.work:work-runtime',
      'androidx.datastore:datastore-preferences-external-protobuf',
      'com.android.tools:desugar_jdk_libs',
      'io.flutter:flutter_embedding_release',
      'org.jetbrains:annotations',
      'com.google.android.gms:play-services-ads-api',
      'com.google.firebase:firebase-common',
    };

    const ads = 'com.google.android.gms:play-services-ads-api';
    const firebase = 'com.google.firebase:firebase-common';
    const gpl = 'is under the GPL without a linking exception';
    const unknown = 'has a licence this check does not know';
    List<String> problems({required bool play}) => licenceProblems(
      packages: packages,
      maven: maven,
      noticed: noticed,
      play: play,
    );
    expect(noticed.values, everyElement(isNotNull));
    expect(problems(play: false), [
      'The Dart package copyleft_widget $gpl',
      'The Dart package mystery $unknown',
      'The Maven library $ads is proprietary',
      'The Maven library $firebase is not in THIRD-PARTY-NOTICES.md',
    ]);
    expect(problems(play: true), [
      'The Dart package copyleft_widget $gpl',
      'The Dart package mystery $unknown',
      'The Maven library $firebase is not in THIRD-PARTY-NOTICES.md',
    ]);
  });
}
