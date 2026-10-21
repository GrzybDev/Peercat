// Checks that every library a build ships is under a licence that may be
// combined with Peercat's GPL, and that THIRD-PARTY-NOTICES.md lists every
// Maven library.
//
// Usage: dart run tool/licences.dart [--play] [<gradle dependency report>...]
// Reads the Dart packages from .dart_tool/package_config.json, the Maven
// libraries from the reports of `gradlew :app:dependencies` and their
// licences from THIRD-PARTY-NOTICES.md. The FOSS build takes no proprietary
// library; --play allows the Google Play libraries that LICENSE-EXCEPTION.md
// permits. Third-party GPL code without a linking exception fails both, since
// only Peercat's own authors grant that permission.
import 'dart:convert';
import 'dart:io';

import 'package:peercat/app/third_party_notices.dart';

/// A licence family, as far as combining with the GPL goes.
enum Licence {
  /// MIT, BSD, Apache 2.0, ISC or zlib.
  permissive,

  /// The Mozilla Public License, the GNU LGPL or the GNU GPL with the
  /// Classpath exception: file- or library-scoped copyleft.
  weakCopyleft,

  /// The GNU GPL or AGPL with no exception for linking.
  strongCopyleft,

  /// Google's terms for the Play libraries, which LICENSE-EXCEPTION.md lets
  /// the Play build combine with Peercat.
  googlePlay,
}

/// The licence of the Maven libraries that THIRD-PARTY-NOTICES.md does not
/// list, by group.
const mavenLicences = <String, Licence>{
  // The Flutter engine, whose licences Flutter writes into every build.
  'io.flutter': .permissive,
  'com.google.android.gms': .googlePlay,
  'com.google.android.ump': .googlePlay,
  'com.google.android.play': .googlePlay,
  'com.android.billingclient': .googlePlay,
  'com.google.android.libraries.ads.mobile.sdk': .googlePlay,
};

/// The licence family of a licence text, or null when it is not one this
/// check knows.
///
/// [text] the text of a LICENSE file.
Licence? licenceOf(String text) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ');
  final head = flat.substring(0, flat.length.clamp(0, 400)).toUpperCase();
  // The MPL names the GPL among its secondary licences.
  if (flat.contains('Mozilla Public License') ||
      head.contains('GNU LESSER GENERAL PUBLIC LICENSE')) {
    return .weakCopyleft;
  }
  if (head.contains('GNU AFFERO GENERAL PUBLIC LICENSE') ||
      head.contains('GNU GENERAL PUBLIC LICENSE')) {
    return flat.contains('Classpath') ? .weakCopyleft : .strongCopyleft;
  }
  const permissive = [
    'Permission is hereby granted, free of charge',
    'Redistribution and use in source and binary forms',
    'Apache License',
    'Permission to use, copy, modify, and/or distribute this software',
    "This software is provided 'as-is', without any express or implied",
  ];
  return permissive.any(flat.contains) ? .permissive : null;
}

/// The Maven libraries a Gradle dependency report names, as group:artifact.
///
/// [report] the output of `gradlew :app:dependencies`.
Set<String> mavenLibraries(String report) => {
  for (final match in RegExp(
    r'[-+\\] ([\w.\-]+):([\w.\-]+):\S',
  ).allMatches(report))
    '${match[1]}:${match[2]}',
};

/// The licences of the Maven libraries that THIRD-PARTY-NOTICES.md names, by
/// group or by group and artifact; a component whose Licence field names more
/// than one text counts as one under a licence this check does not know.
///
/// [notices] the components of THIRD-PARTY-NOTICES.md.
Map<String, Licence?> noticedLibraries(List<Notice> notices) => {
  for (final notice in notices)
    for (final library in notice.maven)
      library: notice.licences.length == 1
          ? licenceOf(notice.licences.single)
          : null,
};

/// What keeps the libraries from being shipped with Peercat.
///
/// [packages] the Dart packages by name, each with its licence text or null
/// when it has none.
/// [maven] the Maven libraries as group:artifact.
/// [noticed] the licences of the Maven libraries that THIRD-PARTY-NOTICES.md
/// names, as [noticedLibraries] reads them.
/// [play] whether this is the Google Play build.
List<String> licenceProblems({
  required Map<String, String?> packages,
  required Set<String> maven,
  required Map<String, Licence?> noticed,
  required bool play,
}) {
  String? refusal(Licence? licence) => switch (licence) {
    null => 'has a licence this check does not know',
    .strongCopyleft => 'is under the GPL without a linking exception',
    .googlePlay when !play => 'is proprietary',
    _ => null,
  };
  final known = {...noticed, ...mavenLicences};
  String? mavenRefusal(String library) {
    if (known.containsKey(library)) return refusal(known[library]);
    // The longest group listed that the library's group falls under.
    for (var group = library.split(':').first; ;) {
      if (known.containsKey(group)) return refusal(known[group]);
      final dot = group.lastIndexOf('.');
      if (dot < 0) return 'is not in THIRD-PARTY-NOTICES.md';
      group = group.substring(0, dot);
    }
  }

  return [
    for (final MapEntry(key: name, value: text) in packages.entries)
      if (refusal(text == null ? null : licenceOf(text)) case final why?)
        'The Dart package $name $why',
    for (final library in maven.toList()..sort())
      if (mavenRefusal(library) case final why?)
        'The Maven library $library $why',
  ];
}

void main(List<String> arguments) {
  final play = arguments.contains('--play');
  final reports = arguments.where((argument) => argument != '--play');
  final problems = licenceProblems(
    packages: _dartPackages(),
    maven: {
      for (final report in reports)
        ...mavenLibraries(File(report).readAsStringSync()),
    },
    noticed: noticedLibraries(
      readNotices(File('THIRD-PARTY-NOTICES.md').readAsStringSync()),
    ),
    play: play,
  );
  if (problems.isEmpty) return;
  stderr.writeln(problems.join('\n'));
  exitCode = 1;
}

// The licence texts of the packages from pub, leaving out the Flutter SDK's
// own, which its NOTICES file covers, and Peercat's.
Map<String, String?> _dartPackages() {
  final config = File('.dart_tool/package_config.json');
  final packages = <String, String?>{};
  final json = jsonDecode(config.readAsStringSync()) as Map<String, Object?>;
  for (final package
      in (json['packages']! as List).cast<Map<String, Object?>>()) {
    final root = Directory.fromUri(config.uri.resolve('${package['rootUri']}'));
    final path = root.absolute.path.replaceAll(r'\', '/');
    if (!path.contains('/Pub/Cache/') && !path.contains('/.pub-cache/')) {
      continue;
    }
    final licence = [
      'LICENSE',
      'LICENSE.md',
      'LICENSE.txt',
      'COPYING',
    ].map((name) => File('${root.path}/$name')).where((f) => f.existsSync());
    packages['${package['name']}'] = licence.isEmpty
        ? null
        : licence.first.readAsStringSync();
  }
  return packages;
}
