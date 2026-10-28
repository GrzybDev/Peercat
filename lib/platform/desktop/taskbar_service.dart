import 'package:nativeapi/nativeapi.dart';

/// Shows overall progress and what needs attention on Peercat's taskbar
/// button, or on its launcher entry on Linux.
class TaskbarService {
  /// Targets the taskbar button of Peercat's main window.
  ///
  /// [window] the main window.
  new(Window window) {
    // Without a primary window, nativeapi puts the progress and the badge on
    // the topmost window of any program on Windows.
    Application.instance.setPrimaryWindow(window);
  }

  double? _progress;
  int _badge = 0;

  /// Shows progress, or clears it when there is nothing to show.
  ///
  /// [fraction] progress from 0 to 1, or null to clear it.
  void setProgress(double? fraction) {
    _progress = fraction;
    Application.instance.setProgressBar(fraction ?? -1);
  }

  /// Shows a number on the button, or clears it.
  ///
  /// [count] the number, or zero to clear it.
  void setBadge(int count) {
    _badge = count;
    Application.instance.setBadgeLabel(count == 0 ? '' : '$count');
  }

  /// Shows the progress and the number again on a new taskbar button, which
  /// Windows creates without them.
  void restore() {
    setProgress(_progress);
    setBadge(_badge);
  }
}
