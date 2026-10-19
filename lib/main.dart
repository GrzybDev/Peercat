import 'dart:io';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/domain/intake_item.dart';
import 'package:peercat/features/intake/intake_provider.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';
import 'package:windows_single_instance/windows_single_instance.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  final strings = lookupAppLocalizations(
    basicLocaleListResolution(
      PlatformDispatcher.instance.locales,
      AppLocalizations.supportedLocales,
    ),
  );
  late final ProviderContainer container;

  DesktopServices? desktop;
  if (Platform.isWindows) {
    // A second launch (another link or file opened from the system) hands its
    // arguments over here and exits.
    await WindowsSingleInstance.ensureSingleInstance(
      arguments,
      'dev_grzyb_peercat',
      onSecondWindow: (secondArguments) {
        container
            .read(intakeProvider.notifier)
            .addAll(IntakeItem.parseAll(secondArguments));
        desktop?.window.show();
      },
    );
    desktop = DesktopServices.start(strings: strings);
  }

  container = ProviderContainer(
    overrides: [desktopServicesProvider.overrideWithValue(desktop)],
  );
  container
      .read(intakeProvider.notifier)
      .addAll(IntakeItem.parseAll(arguments));
  runApp(
    UncontrolledProviderScope(container: container, child: const PeercatApp()),
  );
}
