import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/platform/notifications/notification_service.dart';

void main() {
  const plugin = MethodChannel('dexterous.com/flutter/local_notifications');
  late List<String> calls;

  setUp(() {
    calls = [];
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(plugin, (call) async {
          calls.add(call.method);
          return call.method == 'initialize' ? true : null;
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(plugin, null),
  );

  testWidgets(
    'holds a notification shown during launch until the service is started',
    (tester) async {
      final notifications = NotificationService();
      var shown = false;

      final showing = notifications
          .show(id: 1, title: 'Download finished', body: 'alpha.iso')
          .then((_) => shown = true);
      await tester.pump();

      expect(calls, isEmpty);
      expect(shown, isFalse);

      await notifications.start(
        openLabel: 'Open Peercat',
        channelName: 'Downloads',
        onOpen: () {},
      );
      await showing;

      expect(calls, ['initialize', 'show']);
      expect(shown, isTrue);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
