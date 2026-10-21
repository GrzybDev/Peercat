import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/size_check.dart';

void main() {
  test('counts a file, or every file under a folder', () {
    final folder = Directory.systemTemp.createTempSync('size_check');
    addTearDown(() => folder.deleteSync(recursive: true));
    File('${folder.path}/a.bin').writeAsBytesSync(List.filled(1000, 1));
    Directory('${folder.path}/lib').createSync();
    File('${folder.path}/lib/b.bin').writeAsBytesSync(List.filled(24, 2));

    expect(sizeOf('${folder.path}/a.bin'), 1000);
    expect(sizeOf(folder.path), 1024);
    expect(() => sizeOf('${folder.path}/none'), throwsArgumentError);
  });

  test('has a budget for every build that CI checks', () {
    final budgets = jsonDecode(
      File('tool/footprint_budgets.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final ci = File('.github/workflows/ci.yml').readAsStringSync();

    for (final name in [
      'apk-arm64-v8a',
      'apk-armeabi-v7a',
      'apk-x86_64',
      'windows-folder',
      'linux-x64-bundle',
      'linux-arm64-bundle',
    ]) {
      expect(budgets[name], isA<num>(), reason: name);
    }
    expect(ci, contains('tool/size_check.dart windows-folder'));
  });
}
