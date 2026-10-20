import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/app/desktop_controller.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/intake_item.dart';
import 'package:peercat/features/intake/intake_provider.dart';
import 'package:peercat/features/notifications/notice_controller.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:peercat/platform/desktop/autostart_service.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';
import 'package:peercat/platform/desktop/file_opener.dart';
import 'package:peercat/platform/notifications/notification_service.dart';
import 'package:peercat/platform/system_channel.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  final minimized = arguments.contains(AutostartService.minimizedFlag);
  // The first frame needs the theme, the language and the servers.
  final preferences = loadPreferences();
  final system = SystemChannel();
  // The Linux window can draw its own frame only with a compositor, which
  // the runner tells.
  if (Platform.isLinux) await system.readSettings();
  final desktop = Platform.isWindows || Platform.isLinux
      ? DesktopServices.start(minimized: minimized, system: system)
      : null;
  final notifications = NotificationService();
  final container =
      createAppContainer(
          overrides: [
            notificationServiceProvider.overrideWithValue(notifications),
            desktopServicesProvider.overrideWithValue(desktop),
            if (Platform.isWindows || Platform.isLinux)
              fileOpenerProvider.overrideWithValue(FileOpener()),
            preferencesProvider.overrideWithValue(await preferences),
            appVisibilityProvider.overrideWithValue(
              AppVisibility(window: desktop?.window.visible),
            ),
          ],
        )
        // Keeps every server's session running while no screen shows it, for
        // the tray and notifications.
        ..listen(allSessionsProvider, (_, _) {})
        ..read(intakeProvider.notifier).addAll(IntakeItem.parseAll(arguments));
  runApp(
    UncontrolledProviderScope(container: container, child: const PeercatApp()),
  );

  // Started hidden, Peercat shows no frame and the tray icon is all there is,
  // so the steps below start at once.
  if (!minimized) {
    // The window shows itself once the first frame is rasterised, and Dart
    // shares the platform thread that shows it.
    await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
  }
  final strings = container.read(stringsProvider);
  Future<void> open(String? route) async {
    await desktop?.window.show();
    if (route != null) unawaited(container.read(routerProvider).push(route));
  }

  // Each step starts even when an earlier one fails.
  await Future.wait([
    Future.sync(
      () => system.receiveIntake((items) {
        container.read(intakeProvider.notifier).addAll(items);
        unawaited(desktop?.window.show());
      }),
    ),
    if (Platform.isAndroid)
      Future.sync(
        () => container.listen(
          settingsProvider.select((s) => s.disabledIntake),
          (_, disabled) => unawaited(
            system.offerKinds(
              IntakeKind.values.where((kind) => !disabled.contains(kind)),
            ),
          ),
          fireImmediately: true,
        ),
      ),
    if (desktop != null) DesktopController(container, desktop).start(),
    Future.sync(() async {
      await notifications.start(
        openLabel: strings.trayOpen,
        channelNames: {
          .finished: strings.channelFinished,
          .problems: strings.channelProblems,
          .questions: strings.channelQuestions,
          .connection: strings.channelConnection,
          .added: strings.channelAdded,
          .summary: strings.channelSummary,
        },
        onOpen: (route) => unawaited(open(route)),
      );
      NoticeController(container, notifications).start();
      if (await notifications.launchRoute() case final route?) {
        await open(route);
      }
    }),
  ]);
}
