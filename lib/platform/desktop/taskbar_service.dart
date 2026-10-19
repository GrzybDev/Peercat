import 'package:windows_taskbar/windows_taskbar.dart';

/// Shows overall progress on Peercat's taskbar button.
class TaskbarService {
  /// Shows progress, or clears it when there is nothing to show.
  ///
  /// [fraction] progress from 0 to 1, or null to clear it.
  Future<void> setProgress(double? fraction) async {
    if (fraction == null) {
      await WindowsTaskbar.setProgressMode(TaskbarProgressMode.noProgress);
      return;
    }
    await WindowsTaskbar.setProgressMode(TaskbarProgressMode.normal);
    await WindowsTaskbar.setProgress((fraction * 1000).round(), 1000);
  }
}
