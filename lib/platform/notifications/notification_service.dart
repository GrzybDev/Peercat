import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path/path.dart' as p;

/// Where a notification belongs; Android lists each as a channel the user
/// can tune or silence on its own.
enum NotificationChannel {
  /// Finished downloads.
  finished(Importance.defaultImportance),

  /// Errors and tracker warnings.
  problems(Importance.defaultImportance),

  /// Captchas and questions, which wait for an answer.
  questions(Importance.high),

  /// Connections lost and restored.
  connection(Importance.low),

  /// Items added on a server.
  added(Importance.low),

  /// What changed while Peercat did not watch.
  summary(Importance.defaultImportance);

  new(this._importance);

  final Importance _importance;
}

/// Shows system notifications.
class NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();
  final _connect = Completer<Future<void> Function()>();
  Future<void>? _started;

  // The single channel of pre-release builds, which Android keeps until the
  // app deletes it.
  static const _oldChannel = 'downloads';
  static const _appId = 'dev.grzyb.peercat';

  Map<NotificationChannel, String> _channelNames = const {};

  /// Completes once [start] has connected to the system's notification
  /// service; [show] and [requestPermission] wait for it themselves.
  Future<void> get started =>
      _started ??= _connect.future.then((connect) => connect());

  /// Connects to the system's notification service.
  ///
  /// [openLabel] the label of the action that opens Peercat, where the system
  /// shows one.
  /// [channelNames] the name of each channel, as Android lists them.
  /// [onOpen] called with the route a clicked notification leads to.
  /// [lazily] whether to connect only once something needs the service, as
  /// a check in the background that mostly has nothing to tell does.
  Future<void> start({
    required String openLabel,
    required Map<NotificationChannel, String> channelNames,
    required void Function(String? route) onOpen,
    bool lazily = false,
  }) {
    _channelNames = channelNames;
    Future<void> connect() async {
      await _plugin.initialize(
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
        onDidReceiveNotificationResponse: (response) =>
            onOpen(response.payload),
      );
      final android = _android;
      if (android == null) return;
      await android.deleteNotificationChannel(channelId: _oldChannel);
      for (final channel in NotificationChannel.values) {
        await android.createNotificationChannel(
          AndroidNotificationChannel(
            channel.name,
            channelNames[channel] ?? channel.name,
            importance: channel._importance,
          ),
        );
      }
    }

    // A desktop without a notification service refuses; Peercat runs on,
    // and each notification is refused in turn.
    _connect.complete(
      () => connect().catchError(
        (Object error) => debugPrint('Notifications unavailable: $error'),
      ),
    );
    return lazily ? Future.value() : started;
  }

  /// The route of the notification whose click started Peercat, if one did.
  Future<String?> launchRoute() async {
    await started;
    // Linux notifications cannot start an app.
    if (defaultTargetPlatform == .linux) return null;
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
    return await _android?.requestNotificationsPermission() ?? true;
  }

  /// Whether the system lets Peercat show notifications.
  Future<bool> isPermitted() async {
    await started;
    return await _android?.areNotificationsEnabled() ?? true;
  }

  /// Shows a notification once the service is started.
  ///
  /// [id] identifies the notification; showing the same id replaces it.
  /// [title] the first line.
  /// [body] the text under the title.
  /// [channel] where the notification belongs.
  /// [route] where a click on it leads in the app.
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required NotificationChannel channel,
    String? route,
  }) async {
    await started;
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        payload: route,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channel.name,
            _channelNames[channel] ?? channel.name,
            importance: channel._importance,
            groupKey: channel.name,
          ),
        ),
      );
    } on Object catch (error) {
      // A desktop without a notification service refuses; Peercat runs on.
      debugPrint('Notification not shown: $error');
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
}
