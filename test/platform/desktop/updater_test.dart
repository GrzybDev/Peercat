import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/platform/desktop/updater.dart';

// Velopack's library as the Windows build installs it beside the runner.
const _built = r'build\windows\x64\runner\Release\velopack_libc.dll';

void main() {
  test('reaches Velopack through its C API and passes on its refusal for '
      'a Peercat it did not install', () async {
    await expectLater(
      Updater(File(_built).absolute.path).download(),
      throwsA(
        isA<UpdateFailure>().having(
          (failure) => failure.message,
          'message',
          isNotEmpty,
        ),
      ),
    );
    expect(
      () => Updater(File(_built).absolute.path).applyOnQuit(restart: false),
      throwsA(isA<UpdateFailure>()),
    );
    expect(
      () =>
          Updater(File(_built).absolute.path)
              .applyOnStart(['--minimized', 'magnet:?xt=urn:btih:abc']),
      throwsA(isA<UpdateFailure>()),
    );
  }, skip: !File(_built).existsSync() ? 'needs a Windows build' : false);

  test('a library that does not load, as on a glibc older than '
      "Velopack's, fails like any Velopack call", () async {
    final updater = Updater('missing/libvelopack_libc.so');
    await expectLater(updater.download(), throwsA(isA<UpdateFailure>()));
    expect(
      () => updater.applyOnQuit(restart: false),
      throwsA(isA<UpdateFailure>()),
    );
  });

  test('is there only for a Peercat that Velopack installed', () {
    expect(Updater.create(), isNull, reason: 'the test runs in no install');
  });
}
