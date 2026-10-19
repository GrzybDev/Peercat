import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/features/integration/integration_page.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/notifications/notification_service.dart';

void main() {
  const plugin = MethodChannel('dexterous.com/flutter/local_notifications');
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  late List<MethodCall> calls;
  late bool allowed;

  setUp(() {
    calls = [];
    allowed = true;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(plugin, (call) async {
          calls.add(call);
          return switch (call.method) {
            'initialize' => true,
            'requestNotificationsPermission' => allowed,
            _ => null,
          };
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(plugin, null),
  );

  Future<void> tapTestNotification(WidgetTester tester) async {
    final notifications = NotificationService();
    await notifications.start(
      openLabel: 'Open Peercat',
      channelName: 'Downloads',
      onOpen: () {},
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationServiceProvider.overrideWithValue(notifications),
        ],
        child: const MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: IntegrationPage(),
        ),
      ),
    );
    await tester.tap(find.text('Show a test notification'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'asks Android for permission, then shows the notification in its channel',
    (tester) async {
      await tapTestNotification(tester);

      expect(calls.map((call) => call.method), [
        'initialize',
        'requestNotificationsPermission',
        'show',
      ]);
      final shown = calls.last.arguments as Map<Object?, Object?>;
      expect(shown['title'], 'Download finished');
      expect(
        shown['platformSpecifics'],
        containsPair('channelId', 'downloads'),
      );
      expect(
        shown['platformSpecifics'],
        containsPair('channelName', 'Downloads'),
      );
    },
    variant: android,
  );

  testWidgets('shows nothing when Android refuses notifications', (
    tester,
  ) async {
    allowed = false;

    await tapTestNotification(tester);

    expect(calls.map((call) => call.method), [
      'initialize',
      'requestNotificationsPermission',
    ]);
  }, variant: android);
}
