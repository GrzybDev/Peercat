import 'dart:async';
import 'dart:io';

import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/app/desktop_controller.dart';
import 'package:peercat/app/licences.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/intake_item.dart';
import 'package:peercat/features/intake/intake_provider.dart';
import 'package:peercat/features/notifications/background_check.dart';
import 'package:peercat/features/notifications/live_controller.dart';
import 'package:peercat/features/notifications/notice_controller.dart';
import 'package:peercat/features/sessions/client_factory.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/settings/updates.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:peercat/platform/desktop/autostart_service.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';
import 'package:peercat/platform/desktop/file_opener.dart';
import 'package:peercat/platform/desktop/updater.dart';
import 'package:peercat/platform/mobile/background_checks.dart';
import 'package:peercat/platform/mobile/live_mode.dart';
import 'package:peercat/platform/notifications/notification_service.dart';
import 'package:peercat/platform/system_channel.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = IdentifiedHttp(peercatIdentifier);
  final updater = Platform.isWindows || Platform.isLinux
      ? Updater.create()
      : null;
  try {
    // Before any window or tray icon shows.
    if (updater?.applyOnStart(arguments) ?? false) exit(0);
  } on Object {
    // Whatever fails, also loading Velopack, Peercat starts as it is; its
    // next quit tries again.
  }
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
  final live = Platform.isAndroid ? LiveMode() : null;
  final container =
      createAppContainer(
          overrides: [
            notificationServiceProvider.overrideWithValue(notifications),
            desktopServicesProvider.overrideWithValue(desktop),
            if (Platform.isWindows || Platform.isLinux) ...[
              fileOpenerProvider.overrideWithValue(FileOpener()),
              updaterProvider.overrideWithValue(updater),
            ],
            preferencesProvider.overrideWithValue(await preferences),
            appVisibilityProvider.overrideWithValue(
              AppVisibility(window: desktop?.window.visible),
            ),
            liveModeProvider.overrideWithValue(live),
          ],
        )
        // Keeps every server's session running while no screen shows it, for
        // the tray and notifications.
        ..listen(allSessionsProvider, (_, _) {})
        // Looks for updates while Peercat runs, also in the tray.
        ..listen(updatesProvider, (_, _) {})
        ..read(intakeProvider.notifier).addAll(IntakeItem.parseAll(arguments));
  registerLicences();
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
      await _startNotifications(
        notifications,
        strings,
        onOpen: (route) => unawaited(open(route)),
      );
      final notices = NoticeController(container, notifications)..start();
      if (Platform.isAndroid) {
        final checks = BackgroundChecks()
          ..answer(BackgroundCheck(container, notices).run);
        Future<void> plan() async {
          final every = BackgroundCheck.periodFor(
            container.read(settingsProvider),
            container.read(profilesProvider),
          );
          await checks.plan(
            every != null && await notifications.isPermitted() ? every : null,
          );
        }

        container
          ..listen(settingsProvider, (_, _) => unawaited(plan()))
          ..listen(profilesProvider, (_, _) => unawaited(plan()));
        unawaited(plan());
      }
      if (live != null) LiveController(container, live, notifications).start();
      if (await notifications.launchRoute() case final route?) {
        await open(route);
      }
    }),
  ]);
}

/// Checks the servers once for the notifications, in an engine of its own
/// that Android's WorkManager starts while Peercat does not run.
@pragma('vm:entry-point')
Future<void> backgroundCheck() async {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = IdentifiedHttp(peercatIdentifier);
  DartPluginRegistrant.ensureInitialized();
  final notifications = NotificationService();
  final container = createAppContainer(
    overrides: [
      notificationServiceProvider.overrideWithValue(notifications),
      preferencesProvider.overrideWithValue(await loadPreferences()),
      appVisibilityProvider.overrideWithValue(ValueNotifier(false)),
    ],
  );
  Duration? next;
  try {
    await _startNotifications(
      notifications,
      container.read(stringsProvider),
      onOpen: (_) {},
      lazily: true,
    );
    final notices = NoticeController(
      container,
      notifications,
      inFront: () => false,
      summarize: false,
    )..start();
    next = await BackgroundCheck(container, notices).run();
  } finally {
    container.dispose();
    await BackgroundChecks().checked(next);
  }
}

Future<void> _startNotifications(
  NotificationService notifications,
  AppLocalizations strings, {
  required void Function(String? route) onOpen,
  bool lazily = false,
}) => notifications.start(
  openLabel: strings.trayOpen,
  channelNames: {
    .finished: strings.channelFinished,
    .problems: strings.channelProblems,
    .questions: strings.channelQuestions,
    .connection: strings.channelConnection,
    .added: strings.channelAdded,
    .summary: strings.channelSummary,
  },
  onOpen: onOpen,
  lazily: lazily,
);
