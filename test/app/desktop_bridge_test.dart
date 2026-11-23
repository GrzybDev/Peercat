import 'package:flutter_test/flutter_test.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart';
import 'package:peercat/features/dashboard/dashboard_page.dart';
import 'package:peercat/features/tray/compact_page.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';
import 'package:peercat/platform/desktop/taskbar_service.dart';
import 'package:peercat/platform/desktop/window_service.dart';
import 'package:peercat/platform/system_channel.dart';

import '../support/app_harness.dart';
import '../support/fake_window.dart';

void main() {
  testWidgets('the window switches between the compact page and the page it '
      'left at once, with no transition left to play as it shows', (
    tester,
  ) async {
    final native = FakeWindow(
      const Rectangle(x: 100, y: 80, width: 1280, height: 720),
    );
    final window = WindowService(
      native,
      firstFrameRasterized: Future.value(),
      cloak: native.cloak,
    );
    await pumpPeercat(
      tester,
      overrides: [
        desktopServicesProvider.overrideWithValue(_FakeDesktop(window)),
        associationsProvider.overrideWithValue(null),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.byType(DashboardPage), findsOneWidget);

    await window.showCompact(
      anchor: const Rectangle(x: 1700, y: 1040, width: 24, height: 32),
      workArea: const Rectangle(x: 0, y: 0, width: 1920, height: 1032),
    );
    await tester.pump();

    expect(find.byType(CompactTrayPage), findsOneWidget);
    expect(find.byType(DashboardPage), findsNothing);

    await window.show();
    await tester.pump();

    expect(find.byType(DashboardPage), findsOneWidget);
    expect(find.byType(CompactTrayPage), findsNothing);
  });
}

class _FakeDesktop extends Fake implements DesktopServices {
  new(this.window);

  @override
  final WindowService window;

  @override
  final TaskbarService taskbar = _FakeTaskbar();

  @override
  final SystemChannel system = SystemChannel();
}

class _FakeTaskbar extends Fake implements TaskbarService {
  @override
  void setProgress(double? fraction) {}

  @override
  void setBadge(int count) {}
}
