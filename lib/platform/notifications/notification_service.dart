import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path/path.dart' as p;

/// Shows system notifications.
class NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();
  final _started = Completer<void>();
  late NotificationDetails _details;

  static const _appId = 'dev.grzyb.peercat';

  /// Completes once [start] has connected to the system's notification
  /// service; [show] and [requestPermission] wait for it themselves.
  Future<void> get started => _started.future;

  /// Connects to the system's notification service.
  ///
  /// [openLabel] the label of the action that opens Peercat, where the system
  /// shows one.
  /// [channelName] the name under which Android lists Peercat's notifications.
  /// [onOpen] called with the route a clicked notification leads to.
  Future<void> start({
    required String openLabel,
    required String channelName,
    required void Function(String? route) onOpen,
  }) {
    _details = NotificationDetails(
      android: AndroidNotificationDetails('downloads', channelName),
    );
    final Future<void> initialized = _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('ic_notification'),
        linux: LinuxInitializationSettings(
          defaultActionName: openLabel,
          defaultIcon: ThemeLinuxIcon(_appId),
        ),
        windows: WindowsInitializationSettings(
          appName: 'Peercat',
          appUserModelId: _appId,
          // Identifies Peercat's notification handler to Windows; keep it.
          guid: 'b9f65d76-963f-487f-b5a4-91928f8f42a6',
          iconPath: p.join(
            p.dirname(Platform.resolvedExecutable),
            'data',
            'flutter_assets',
            'branding',
            'logo-256.png',
          ),
        ),
      ),
      onDidReceiveNotificationResponse: (response) => onOpen(response.payload),
    );
    // A desktop without a notification service refuses; Peercat runs on,
    // and each notification is refused in turn.
    _started.complete(
      initialized.catchError(
        (Object error) => debugPrint('Notifications unavailable: $error'),
      ),
    );
    return started;
  }

  /// The route of the notification whose click started Peercat, if one did.
  Future<String?> launchRoute() async {
    await started;
    final details = await _plugin.getNotificationAppLaunchDetails();
    return details?.didNotificationLaunchApp ?? false
        ? details!.notificationResponse?.payload
        : null;
  }

  /// Asks for permission to show notifications where the system requires
  /// one, once the service is started.
  ///
  /// Returns whether notifications may be shown.
  Future<bool> requestPermission() async {
    await started;
    return await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission() ??
        true;
  }

  /// Shows a notification once the service is started.
  ///
  /// [id] identifies the notification; showing the same id replaces it.
  /// [title] the first line.
  /// [body] the text under the title.
  /// [route] where a click on it leads in the app.
  Future<void> show({
    required int id,
    required String title,
    required String body,
    String? route,
  }) async {
    await started;
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        payload: route,
        notificationDetails: _details,
      );
    } on Object catch (error) {
      // A desktop without a notification service refuses; Peercat runs on.
      debugPrint('Notification not shown: $error');
    }
  }
}
