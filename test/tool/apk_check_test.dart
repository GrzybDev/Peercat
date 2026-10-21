import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/apk_check.dart';

void _u16(BytesBuilder out, int value) => out.add(
  (ByteData(2)..setUint16(0, value, Endian.little)).buffer.asUint8List(),
);

void _u32(BytesBuilder out, int value) => out.add(
  (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List(),
);

void _u64(BytesBuilder out, int value) => out.add(
  (ByteData(8)..setUint64(0, value, Endian.little)).buffer.asUint8List(),
);

// An APK of stored or deflated entries, with a signing block of the given
// pair ids before its central directory.
Uint8List _apk(
  Map<String, List<int>> files, {
  List<int> signing = const [],
  bool deflate = false,
}) {
  final entries = BytesBuilder();
  final central = BytesBuilder();
  for (final MapEntry(key: name, value: bytes) in files.entries) {
    final offset = entries.length;
    final encoded = utf8.encode(name);
    final stored = deflate ? ZLibEncoder(raw: true).convert(bytes) : bytes;
    _u32(entries, 0x04034b50);
    for (final value in [20, 0, if (deflate) 8 else 0, 0, 0]) {
      _u16(entries, value);
    }
    for (final value in [0, stored.length, bytes.length]) {
      _u32(entries, value);
    }
    _u16(entries, encoded.length);
    _u16(entries, 0);
    entries
      ..add(encoded)
      ..add(stored);
    _u32(central, 0x02014b50);
    for (final value in [20, 20, 0, if (deflate) 8 else 0, 0, 0]) {
      _u16(central, value);
    }
    for (final value in [0, stored.length, bytes.length]) {
      _u32(central, value);
    }
    for (final value in [encoded.length, 0, 0, 0, 0]) {
      _u16(central, value);
    }
    _u32(central, 0);
    _u32(central, offset);
    central.add(encoded);
  }
  final block = BytesBuilder();
  if (signing.isNotEmpty) {
    final pairs = BytesBuilder();
    for (final id in signing) {
      _u64(pairs, 4 + 3);
      _u32(pairs, id);
      pairs.add([1, 2, 3]);
    }
    final size = pairs.length + 8 + 16;
    _u64(block, size);
    block.add(pairs.takeBytes());
    _u64(block, size);
    block.add(ascii.encode('APK Sig Block 42'));
  }
  final directory = entries.length + block.length;
  final count = files.length;
  final out = BytesBuilder()
    ..add(entries.takeBytes())
    ..add(block.takeBytes());
  final centralBytes = central.takeBytes();
  out.add(centralBytes);
  _u32(out, 0x06054b50);
  for (final value in [0, 0, count, count]) {
    _u16(out, value);
  }
  _u32(out, centralBytes.length);
  _u32(out, directory);
  _u16(out, 0);
  return out.takeBytes();
}

List<int> _utf16(String text) => [
  for (final unit in text.codeUnits) ...[unit & 0xff, unit >> 8],
];

void main() {
  const v2Signature = 0x7109871a;

  test('passes an APK of Peercat alone, signed without dependency '
      'metadata', () {
    final apk = _apk(
      {
        'AndroidManifest.xml': _utf16('android.permission.INTERNET'),
        'classes.dex': ascii.encode('Ldev/grzyb/peercat/MainActivity;'),
        'lib/arm64-v8a/libapp.so': [1, 2, 3],
      },
      signing: [v2Signature],
    );

    expect(apkProblems(apk), isEmpty);
  });

  test('names the Google classes, the advertising id, the dependency '
      'metadata and the desktop library', () {
    final apk = _apk(
      {
        'AndroidManifest.xml': _utf16(
          'com.google.android.gms.permission.AD_ID',
        ),
        'classes.dex': ascii.encode('Ldev/grzyb/peercat/MainActivity;'),
        'classes2.dex': ascii.encode(
          'Lcom/google/android/gms/ads/MobileAds;'
          'Lcom/google/firebase/FirebaseApp;',
        ),
        'lib/arm64-v8a/libcnativeapi.so': [1],
      },
      signing: [v2Signature, 0x504b4453],
      deflate: true,
    );

    expect(apkProblems(apk), [
      'lib/arm64-v8a/libcnativeapi.so is desktop-only code',
      'classes2.dex has classes of Lcom/google/android/gms/',
      'classes2.dex has classes of Lcom/google/firebase/',
      'AndroidManifest.xml asks for com.google.android.gms.permission.AD_ID',
      'the signature carries dependency metadata',
    ]);
  });

  test('passes an unsigned APK', () {
    expect(
      apkProblems(
        _apk({'classes.dex': ascii.encode('Ldev/grzyb/peercat/MainActivity;')}),
      ),
      isEmpty,
    );
  });
}
