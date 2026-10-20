import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/platform/notifications/notification_service.dart';

void main() {
  const plugin = MethodChannel('dexterous.com/flutter/local_notifications');
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  late List<String> calls;
  late Object? shown;
  late bool allowed;

  setUp(() {
    calls = [];
    shown = null;
    allowed = true;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(plugin, (call) async {
          calls.add(call.method);
          if (call.method == 'show') shown = call.arguments;
          return switch (call.method) {
            'initialize' => true,
            'requestNotificationsPermission' => allowed,
            _ => null,
          };
        });
  });

  Future<NotificationService> started() async {
    final notifications = NotificationService();
    await notifications.start(
      openLabel: 'Open Peercat',
      channelNames: const {.finished: 'Finished downloads'},
      onOpen: (_) {},
    );
    return notifications;
  }

  testWidgets(
    'asks Android for permission, then shows the notification in its channel',
    (tester) async {
      final notifications = await started();

      if (await notifications.requestPermission()) {
        await notifications.show(
          id: 1,
          title: 'Download finished',
          body: 'alpha.iso',
          channel: .finished,
          route: '/transfers',
        );
      }

      expect(calls, [
        'initialize',
        'deleteNotificationChannel',
        for (final _ in NotificationChannel.values) 'createNotificationChannel',
        'requestNotificationsPermission',
        'show',
      ]);
      final arguments = shown! as Map<Object?, Object?>;
      expect(arguments['title'], 'Download finished');
      expect(arguments['payload'], '/transfers');
      expect(
        arguments['platformSpecifics'],
        allOf(
          containsPair('channelId', 'finished'),
          containsPair('channelName', 'Finished downloads'),
        ),
      );
    },
    variant: android,
  );

  testWidgets('reports a refusal of notifications', (tester) async {
    allowed = false;
    final notifications = await started();

    expect(await notifications.requestPermission(), isFalse);
    expect(calls.last, 'requestNotificationsPermission');
  }, variant: android);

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
          .show(
            id: 1,
            title: 'Download finished',
            body: 'alpha.iso',
            channel: .finished,
          )
          .then((_) => shown = true);
      await tester.pump();

      expect(calls, isEmpty);
      expect(shown, isFalse);

      await notifications.start(
        openLabel: 'Open Peercat',
        channelNames: const {},
        onOpen: (_) {},
      );
      await showing;

      expect(calls.first, 'initialize');
      expect(calls.last, 'show');
      expect(shown, isTrue);
    },
    variant: android,
  );

  testWidgets('started lazily, connects only for the first notification', (
    tester,
  ) async {
    final notifications = NotificationService();

    await notifications.start(
      openLabel: 'Open Peercat',
      channelNames: const {},
      onOpen: (_) {},
      lazily: true,
    );
    await tester.pump();

    expect(calls, isEmpty);

    await notifications.show(
      id: 1,
      title: 'Download finished',
      body: 'alpha.iso',
      channel: .finished,
    );
    await notifications.show(
      id: 2,
      title: 'Download finished',
      body: 'bravo.iso',
      channel: .finished,
    );

    expect(calls.where((call) => call == 'initialize'), hasLength(1));
    expect(calls.first, 'initialize');
    expect(calls.where((call) => call == 'show'), hasLength(2));
  }, variant: android);
}
