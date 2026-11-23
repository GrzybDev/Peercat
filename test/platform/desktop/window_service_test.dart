import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart';
import 'package:peercat/platform/desktop/window_service.dart';

import '../../support/fake_window.dart';

const _fullBounds = Rectangle(x: 100, y: 80, width: 1280, height: 720);
// A 1920 x 1080 screen with the taskbar at the bottom.
const _workArea = Rectangle(x: 0, y: 0, width: 1920, height: 1032);
const _trayIcon = Rectangle(x: 1700, y: 1040, width: 24, height: 32);
const _compactBounds = Rectangle(x: 1522, y: 420, width: 380, height: 600);

void main() {
  test('shows the window only once its first frame is rasterised', () async {
    final window = FakeWindow(_fullBounds);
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

  test('places the compact window above the tray icon, inside the screen', () {
    expect(
      WindowService.compactBounds(anchor: _trayIcon, workArea: _workArea),
      _compactBounds,
      reason: 'centred on the icon would reach past the right edge',
    );
    expect(
      WindowService.compactBounds(
        anchor: const Rectangle(x: 900, y: 0, width: 24, height: 32),
        workArea: const Rectangle(x: 0, y: 48, width: 1920, height: 1032),
      ),
      const Rectangle(x: 722, y: 60, width: 380, height: 600),
      reason: 'a taskbar at the top opens it below',
    );
  });

  test('the compact window hides when the user turns elsewhere and gives '
      'the window back its full size', () async {
    final window = FakeWindow(_fullBounds);
    final service = WindowService(
      window,
      firstFrameRasterized: Future.value(),
      shown: false,
    )..start();
    final modes = <WindowMode>[];
    service.mode.addListener(() => modes.add(service.mode.value));

    await service.showCompact(anchor: _trayIcon, workArea: _workArea);

    expect(window.bounds.width, 380);
    expect(window.onTop, isTrue);
    expect(window.inTaskbar, isFalse);
    expect(service.visible.value, isTrue);

    window.emit(const WindowBlurredEvent(windowId: 1));

    expect(service.visible.value, isFalse);
    expect(window.bounds, _fullBounds);
    expect(window.onTop, isFalse);
    expect(service.justHidCompact, isTrue);
    expect(modes, [WindowMode.compact, WindowMode.full]);

    await service.showCompact(anchor: _trayIcon, workArea: _workArea);
    await service.show();

    expect(window.bounds, _fullBounds, reason: 'the full window again');
    expect(window.inTaskbar, isTrue);
    expect(service.mode.value, WindowMode.full);
  });

  test('a maximised window opens compact without appearing at its full '
      'place on the way, and opens full maximised from the start', () async {
    final window = FakeWindow(_fullBounds)..maximized = true;
    final service = WindowService(
      window,
      firstFrameRasterized: Future.value(),
      shown: false,
      cloak: window.cloak,
    )..start();

    await service.showCompact(anchor: _trayIcon, workArea: _workArea);

    expect(window.seen, [(_compactBounds, maximized: false)]);

    window.seen.clear();
    await service.show();

    expect(window.seen, [
      (_fullBounds, maximized: true),
    ], reason: 'not first at its restored size, nor at the compact place');
  });

  test('listens to the window only while it shows, so the system-wide '
      'hooks behind the events are gone in the tray', () async {
    final window = FakeWindow(_fullBounds);
    final service = WindowService(
      window,
      firstFrameRasterized: Future.value(),
      shown: false,
    )..start();

    expect(window.listeners, 0, reason: 'a hidden start lets go at once');

    await service.show();
    expect(window.listeners, 1);

    service.hideToTray();
    expect(window.listeners, 0);

    await service.showCompact(anchor: _trayIcon, workArea: _workArea);
    expect(window.listeners, 1, reason: 'the compact window hides on blur');
  });

  test('the own close button does what closing is set to, and only hides '
      'the compact window', () async {
    final window = FakeWindow(_fullBounds);
    var asked = 0;
    final service = WindowService(window, firstFrameRasterized: Future.value())
      ..start()
      ..onCloseRequested = (() => asked++)
      ..close();
    expect(asked, 1);
    expect(window.calls, isNot(contains('hide')));

    await service.showCompact(anchor: _trayIcon, workArea: _workArea);
    service.close();
    expect(asked, 1);
    expect(window.calls, contains('hide'));
    expect(service.mode.value, WindowMode.full);
  });

  test('keeps the system frame where the app cannot draw its own', () {
    final own = FakeWindow(_fullBounds);
    final system = FakeWindow(_fullBounds);

    WindowService(own, firstFrameRasterized: Future.value()).start();
    WindowService(
      system,
      firstFrameRasterized: Future.value(),
      ownFrame: false,
    ).start();

    expect(own.titleBar, TitleBarStyle.hidden);
    expect(system.titleBar, isNull);
  });
}
