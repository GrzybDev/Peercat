// Checks that FOSS APKs carry nothing of Google's proprietary libraries and
// nothing F-Droid refuses.
//
// Usage: dart run tool/apk_check.dart <apk>...
// Fails when an APK holds classes of the Google Play libraries or Firebase,
// asks for the advertising id, carries Google's block of dependency metadata
// in its signature, or ships the desktop-only libcnativeapi.so.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The class prefixes of the Google Play libraries, Firebase and Play
/// Billing, as dex files name them.
const proprietaryClasses = [
  'Lcom/google/android/gms/',
  'Lcom/google/android/play/',
  'Lcom/google/android/libraries/ads/',
  'Lcom/google/android/ump/',
  'Lcom/google/firebase/',
  'Lcom/android/billingclient/',
];

const _adId = 'com.google.android.gms.permission.AD_ID';

// The id under which Android Gradle Plugin stores encrypted dependency
// metadata in the APK signing block.
const _dependencyMetadata = 0x504b4453;

/// What is wrong with an APK, or nothing.
///
/// [apk] the APK's bytes.
List<String> apkProblems(Uint8List apk) {
  final entries = _entries(apk);
  return [
    for (final name in entries.keys)
      if (name.endsWith('/libcnativeapi.so')) '$name is desktop-only code',
    for (final MapEntry(key: name, value: read) in entries.entries)
      if (RegExp(r'^classes\d*\.dex$').hasMatch(name))
        for (final prefix in proprietaryClasses)
          if (_contains(read(), ascii.encode(prefix)))
            '$name has classes of $prefix',
    if (entries['AndroidManifest.xml'] case final read?)
      if (_contains(read(), ascii.encode(_adId)) ||
          _contains(read(), _utf16(_adId)))
        'AndroidManifest.xml asks for $_adId',
    if (_signingBlockIds(apk).contains(_dependencyMetadata))
      'the signature carries dependency metadata',
  ];
}

void main(List<String> arguments) {
  if (arguments.isEmpty) {
    stderr.writeln('Usage: dart run tool/apk_check.dart <apk>...');
    exitCode = 64;
    return;
  }
  for (final path in arguments) {
    final problems = apkProblems(File(path).readAsBytesSync());
    for (final problem in problems) {
      stderr.writeln('$path: $problem');
    }
    if (problems.isNotEmpty) exitCode = 1;
  }
}

// The entries of a ZIP archive by name, each read when asked for.
Map<String, Uint8List Function()> _entries(Uint8List zip) {
  final data = ByteData.sublistView(zip);
  final end = _endOfCentralDirectory(zip);
  var at = data.getUint32(end + 16, Endian.little);
  final count = data.getUint16(end + 10, Endian.little);
  final entries = <String, Uint8List Function()>{};
  for (var i = 0; i < count; i++) {
    final method = data.getUint16(at + 10, Endian.little);
    final compressed = data.getUint32(at + 20, Endian.little);
    final nameLength = data.getUint16(at + 28, Endian.little);
    final extraLength = data.getUint16(at + 30, Endian.little);
    final commentLength = data.getUint16(at + 32, Endian.little);
    final local = data.getUint32(at + 42, Endian.little);
    final name = utf8.decode(zip.sublist(at + 46, at + 46 + nameLength));
    entries[name] = () {
      final start =
          local +
          30 +
          data.getUint16(local + 26, Endian.little) +
          data.getUint16(local + 28, Endian.little);
      final bytes = zip.sublist(start, start + compressed);
      return method == 0
          ? bytes
          : Uint8List.fromList(ZLibDecoder(raw: true).convert(bytes));
    };
    at += 46 + nameLength + extraLength + commentLength;
  }
  return entries;
}

int _endOfCentralDirectory(Uint8List zip) {
  for (var at = zip.length - 22; at >= 0; at--) {
    if (zip[at] == 0x50 &&
        zip[at + 1] == 0x4b &&
        zip[at + 2] == 0x05 &&
        zip[at + 3] == 0x06) {
      return at;
    }
  }
  throw const FormatException('Not a ZIP archive');
}

// The ids of the pairs in the APK signing block, which sits right before the
// central directory; none for an unsigned APK.
List<int> _signingBlockIds(Uint8List apk) {
  final data = ByteData.sublistView(apk);
  final directory = data.getUint32(
    _endOfCentralDirectory(apk) + 16,
    Endian.little,
  );
  const magic = 'APK Sig Block 42';
  if (directory < 32 ||
      ascii.decode(apk.sublist(directory - 16, directory)) != magic) {
    return const [];
  }
  final size = data.getUint64(directory - 24, Endian.little);
  final ids = <int>[];
  var at = directory - size;
  while (at < directory - 24) {
    final length = data.getUint64(at, Endian.little);
    ids.add(data.getUint32(at + 8, Endian.little));
    at += 8 + length;
  }
  return ids;
}

Uint8List _utf16(String text) => Uint8List.fromList([
  for (final unit in text.codeUnits) ...[unit & 0xff, unit >> 8],
]);

bool _contains(Uint8List haystack, List<int> needle) {
  final first = needle.first;
  for (
    var i = haystack.indexOf(first);
    i >= 0 && i <= haystack.length - needle.length;
    i = haystack.indexOf(first, i + 1)
  ) {
    var j = 1;
    while (j < needle.length && haystack[i + j] == needle[j]) {
      j++;
    }
    if (j == needle.length) return true;
  }
  return false;
}
