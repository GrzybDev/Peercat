import 'package:flutter_test/flutter_test.dart';
import 'package:nativeapi/nativeapi.dart' show Application, Rectangle, Window;
import 'package:peercat/platform/desktop/taskbar_service.dart';

import '../../support/fake_window.dart';

/// nativeapi's rule on Windows: the progress and the badge go to the primary
/// window, or to the topmost window of any program when there is none.
class _Application extends Fake implements Application {
  new(this._topmost);

  final Window _topmost;
  Window? _primary;

  /// Each progress and badge change with the window it went to.
  final shown = <(Window, Object)>[];

  @override
  void setPrimaryWindow(Window? window) => _primary = window;

  @override
  bool setProgressBar(double progress) {
    shown.add((_primary ?? _topmost, progress));
    return true;
  }

  @override
  bool setBadgeLabel(String label) {
    shown.add((_primary ?? _topmost, label));
    return true;
  }
}

void main() {
  test('progress and badge reach only the main window, also on a new '
      'taskbar button', () {
    final main = FakeWindow(
      const Rectangle(x: 0, y: 0, width: 800, height: 600),
    );
    final otherApp = FakeWindow(
      const Rectangle(x: 100, y: 100, width: 400, height: 300),
    );
    final application = _Application(otherApp);
    final taskbar = TaskbarService(main, application)
      ..setProgress(0.4)
      ..setBadge(3)
      ..setProgress(null)
      ..restore();

    expect(application.shown, [
      (main, 0.4),
      (main, '3'),
      (main, -1.0),
      (main, -1.0),
      (main, '3'),
    ]);

    taskbar
      ..setBadge(0)
      ..restore();
    expect(application.shown.skip(5), [(main, ''), (main, -1.0), (main, '')]);
  });
}
