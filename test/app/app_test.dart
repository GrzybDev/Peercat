import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/platform/notifications/notification_service.dart';

void main() {
  testWidgets('follows the system between the light and dark themes', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = .dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationServiceProvider.overrideWithValue(NotificationService()),
        ],
        child: const PeercatApp(),
      ),
    );
    PeercatColors colors() =>
        PeercatColors.of(tester.element(find.byType(Scaffold)));

    expect(colors().bg, PeercatColors.dark.bg);

    tester.platformDispatcher.platformBrightnessTestValue = .light;
    await tester.pumpAndSettle();

    expect(colors().bg, PeercatColors.light.bg);
  });
}
