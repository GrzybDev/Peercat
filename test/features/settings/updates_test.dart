import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/settings/updates.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';
import 'package:peercat/platform/desktop/updater.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/app_harness.dart';

/// Velopack with a new version, or a failure.
final class _Velopack extends Updater {
  new({this.newVersion, this.fails = false, this.applyFails = false})
    : super('velopack_libc.dll');

  final String? newVersion;
  bool fails;
  final bool applyFails;
  int downloads = 0;
  final applied = <bool>[];

  /// Holds the downloads until it completes.
  Completer<void>? held;

  @override
  Future<String?> download() async {
    downloads++;
    await held?.future;
    if (fails) throw const UpdateFailure('No network');
    return newVersion;
  }

  @override
  bool applyOnQuit({required bool restart, List<String> arguments = const []}) {
    applied.add(restart);
    if (applyFails) throw const UpdateFailure('Update.exe is missing');
    return true;
  }
}

/// The desktop's hook for the end of the app.
final class _Desktop extends Fake implements DesktopServices {
  @override
  bool Function()? beforeQuit;
}

Future<void> _about(
  WidgetTester tester,
  Updater updater, {
  DateTime Function()? clock,
}) async {
  tester.view
    ..physicalSize = const Size(1200, 1600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = await pumpPeercat(
    tester,
    settings: const AppSettings(startScreen: .transfers),
    overrides: [
      updaterProvider.overrideWithValue(updater),
      if (clock != null) clockProvider.overrideWithValue(clock),
    ],
  );
  container.read(routerProvider).go('/settings/about');
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an installed Peercat looks a minute after its start, then '
      'offers to restart into the downloaded version', (tester) async {
    final velopack = _Velopack(newVersion: '1.0.1');
    await _about(tester, velopack);

    expect(find.text('Not looked for yet'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();

    expect(velopack.downloads, 1);
    expect(
      find.text(
        'Version 1.0.1 is ready and installs when Peercat restarts or quits',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Restart'));
    // Peercat quits now; the spinner turns until it is gone.
    await tester.pump();
    expect(velopack.applied, [true]);
  });

  testWidgets('a look by hand tells when Peercat is up to date or the look '
      'failed, and turning daily looks off stops them', (tester) async {
    final velopack = _Velopack();
    await _about(tester, velopack);

    await tester.tap(find.text('Check now'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Peercat is up to date · looked at'), findsOne);

    await tester.tap(find.text('Look for updates every day'));
    await tester.pump(const Duration(days: 2));
    await tester.pumpAndSettle();
    expect(velopack.downloads, 1, reason: 'only the look by hand');
  });

  testWidgets('a failed look says so', (tester) async {
    await _about(tester, _Velopack(fails: true));

    await tester.tap(find.text('Check now'));
    await tester.pumpAndSettle();
    expect(find.text('Could not look for a new version'), findsOneWidget);
  });

  testWidgets('a failed look is tried again within the hour, and a good one '
      'waits a day by the clock, which runs on while the computer sleeps', (
    tester,
  ) async {
    var now = DateTime(2026, 10, 21, 9);
    final velopack = _Velopack(fails: true);
    await _about(tester, velopack, clock: () => now);

    await tester.pump(const Duration(minutes: 1));
    expect(velopack.downloads, 1);
    velopack.fails = false;
    await tester.pump(const Duration(hours: 1));
    expect(velopack.downloads, 2, reason: 'the failed look again');
    await tester.pump(const Duration(hours: 5));
    expect(velopack.downloads, 2, reason: 'up to date for a day');
    // A night of sleep moves the clock, but no timer.
    now = now.add(const Duration(days: 1));
    await tester.pump(const Duration(hours: 1));
    expect(velopack.downloads, 3);
  });

  testWidgets('a version that fails to install says so, and Peercat can '
      'look again', (tester) async {
    await _about(tester, _Velopack(newVersion: '1.0.1', applyFails: true));
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Restart'));
    await tester.pumpAndSettle();
    expect(find.text('Could not install version 1.0.1'), findsOneWidget);
    expect(find.text('Check now'), findsOneWidget);
  });

  test('quitting hands a ready version to Velopack even when it fails, and '
      'ends at once while a look waits in Velopack', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final desktop = _Desktop();
    final velopack = _Velopack(newVersion: '1.0.1', applyFails: true)
      ..held = Completer();
    final container = ProviderContainer(
      overrides: [
        preferencesProvider.overrideWithValue(await loadPreferences()),
        updaterProvider.overrideWithValue(velopack),
        desktopServicesProvider.overrideWithValue(desktop),
      ],
    );
    addTearDown(container.dispose);
    container.read(updatesProvider);
    final quit = desktop.beforeQuit!;

    expect(quit(), isFalse);
    expect(velopack.applied, isEmpty);
    final look = container.read(updatesProvider.notifier).check();
    expect(quit(), isTrue, reason: 'the look cannot be stopped');
    velopack.held!.complete();
    await look;
    expect(container.read(updatesProvider).phase, UpdatePhase.ready);
    expect(quit(), isFalse);
    expect(velopack.applied, [false]);
  });

  testWidgets('a Peercat that Velopack did not install shows no updates', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1200, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pumpPeercat(
      tester,
      settings: const AppSettings(startScreen: .transfers),
    );
    container.read(routerProvider).go('/settings/about');
    await tester.pumpAndSettle();
    expect(find.text('Updates'), findsNothing);
  });
}
