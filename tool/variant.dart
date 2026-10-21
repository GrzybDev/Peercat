// Switches the checkout between Peercat's two builds and checks that the
// FOSS build carries nothing of the Google Play one.
//
// Usage: dart run tool/variant.dart play|foss|check
// play writes pubspec_overrides.yaml, which points peercat_ads at the AdMob
// package, and foss deletes it; both then run `flutter pub get`. check
// changes nothing and fails when the lock, the package config or the code
// would let Play code into a FOSS build.
import 'dart:io';

const _overrides = 'pubspec_overrides.yaml';
const _backToFoss = 'run `dart run tool/variant.dart foss`';

/// What only the Google Play build may name.
const playPackages = ['google_mobile_ads', 'packages/ads_admob'];

/// The files that may place an ad.
const adPlaces = [
  'lib/features/dashboard/dashboard_page.dart',
  'lib/features/stats/stats_page.dart',
];

/// The overrides that make a checkout build the Google Play variant.
const playOverrides = '''
# Written by tool/variant.dart for the Google Play build; never commit it.
dependency_overrides:
  peercat_ads:
    path: packages/ads_admob
''';

/// The problems that would let Play code into a FOSS build.
///
/// [lock] the committed pubspec.lock.
/// [packageConfig] .dart_tool/package_config.json, or null before the first
/// `pub get`.
/// [sources] the Dart files under lib by their path, with `/` separators.
List<String> fossProblems({
  required String lock,
  required String? packageConfig,
  required Map<String, String> sources,
}) => [
  for (final name in playPackages)
    if (lock.contains(name)) 'pubspec.lock names $name',
  if (packageConfig != null)
    for (final name in playPackages)
      if (packageConfig.contains(name.split('/').last))
        '.dart_tool/package_config.json names $name: $_backToFoss',
  for (final MapEntry(key: path, value: source) in sources.entries)
    if (source.contains('AdSlot(') && !adPlaces.contains(path))
      '$path places an ad, which only ${adPlaces.join(' and ')} may',
];

Future<void> main(List<String> arguments) async {
  switch (arguments) {
    case ['play']:
      File(_overrides).writeAsStringSync(playOverrides);
      await _pubGet();
    case ['foss']:
      final overrides = File(_overrides);
      if (overrides.existsSync()) overrides.deleteSync();
      await _pubGet();
    case ['check']:
      final config = File('.dart_tool/package_config.json');
      final problems = fossProblems(
        lock: File('pubspec.lock').readAsStringSync(),
        packageConfig: config.existsSync() ? config.readAsStringSync() : null,
        sources: {
          for (final file in Directory('lib').listSync(recursive: true))
            if (file is File && file.path.endsWith('.dart'))
              file.path.replaceAll(r'\', '/'): file.readAsStringSync(),
        },
      );
      if (problems.isEmpty) return;
      stderr.writeln(problems.join('\n'));
      exitCode = 1;
    default:
      stderr.writeln('Usage: dart run tool/variant.dart play|foss|check');
      exitCode = 64;
  }
}

Future<void> _pubGet() async {
  final pub = await Process.start(
    'flutter',
    ['pub', 'get'],
    runInShell: true,
    mode: ProcessStartMode.inheritStdio,
  );
  exitCode = await pub.exitCode;
}
