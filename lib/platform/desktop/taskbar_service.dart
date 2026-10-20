import 'package:nativeapi/nativeapi.dart';

/// Shows overall progress and what needs attention on Peercat's taskbar
/// button, or on its launcher entry on Linux.
class TaskbarService {
  /// Shows progress, or clears it when there is nothing to show.
  ///
  /// [fraction] progress from 0 to 1, or null to clear it.
  void setProgress(double? fraction) =>
      Application.instance.setProgressBar(fraction ?? -1);

  /// Shows a number on the button, or clears it.
  ///
  /// [count] the number, or zero to clear it.
  void setBadge(int count) =>
      Application.instance.setBadgeLabel(count == 0 ? '' : '$count');
}
