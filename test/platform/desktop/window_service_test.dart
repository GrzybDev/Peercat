import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart';
import 'package:peercat/platform/desktop/window_service.dart';

void main() {
  test('shows the window only once its first frame is rasterised', () async {
    final window = _FakeWindow();
    final rasterized = Completer<void>();
    final service = WindowService(
      window,
      firstFrameRasterized: rasterized.future,
    );

    // Like a launch handed over under --minimized before the first frame.
    final showing = service.show();
    await pumpEventQueue();

    expect(window.calls, isEmpty);

    rasterized.complete();
    await showing;

    expect(window.calls, ['visible in taskbar', 'show', 'focus']);

    window.calls.clear();
    await service.show();

    expect(window.calls, ['visible in taskbar', 'show', 'focus']);
  });
}

class _FakeWindow extends Fake implements Window {
  final calls = <String>[];

  @override
  set isVisibleInTaskbar(bool value) {
    if (value) calls.add('visible in taskbar');
  }

  @override
  void show() => calls.add('show');

  @override
  void focus() => calls.add('focus');
}
