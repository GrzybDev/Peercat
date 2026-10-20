import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/desktop_bridge.dart';
import 'package:peercat/app/router.dart';
import 'package:peercat/app/theme/peercat_theme.dart';
import 'package:peercat/app/window_title_bar.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/features/add/drop_zone.dart';
import 'package:peercat/features/add/intake_listener.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';

/// The app's navigation, opened on the start screen chosen in the settings.
final routerProvider = Provider<GoRouter>((ref) {
  final start = ref.read(settingsProvider).startScreen;
  final router = createRouter(
    initial: start == .transfers ? '/transfers' : '/',
  );
  ref.onDispose(router.dispose);
  return router;
});

/// The root widget of Peercat.
class PeercatApp extends ConsumerWidget {
  /// Creates the root widget.
  const new({super.key});

  // Built once: rebuilt themes never compare equal, and every change of the
  // theme animates the whole app.
  static final ThemeData _theme = PeercatTheme.light();
  static final ThemeData _darkTheme = PeercatTheme.dark();
  static final ThemeData _blackTheme = PeercatTheme.dark(pureBlack: true);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktop = ref.watch(desktopServicesProvider);
    final (theme, pureBlack, language) = ref.watch(
      settingsProvider.select((s) => (s.theme, s.pureBlack, s.language)),
    );
    final visibility = ref.watch(appVisibilityProvider);

    return MaterialApp.router(
      routerConfig: ref.watch(routerProvider),
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      // The generated list brings the SDK's Material localisations, which the
      // material_ui widgets do not read.
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: language == null ? null : Locale(language),
      theme: _theme,
      darkTheme: pureBlack ? _blackTheme : _darkTheme,
      themeMode: switch (theme) {
        ThemeChoice.system => ThemeMode.system,
        ThemeChoice.light => ThemeMode.light,
        ThemeChoice.dark => ThemeMode.dark,
      },
      // While Peercat is hidden nothing animates, and providers that only
      // widgets listen to pause.
      builder: (context, child) => ValueListenableBuilder(
        valueListenable: visibility,
        builder: (context, visible, child) =>
            TickerMode(enabled: visible, child: child!),
        child: IntakeListener(
          child: _framed(switch (defaultTargetPlatform) {
            // The title bar stays above the drop overlay.
            .windows || .linux => DropZone(child: child!),
            _ => child!,
          }, desktop),
        ),
      ),
    );
  }

  static Widget _framed(Widget child, DesktopServices? desktop) =>
      desktop == null
      ? child
      : ValueListenableBuilder(
          valueListenable: desktop.system.reducedMotion,
          builder: (context, reduced, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations:
                  reduced || MediaQuery.disableAnimationsOf(context),
            ),
            child: child!,
          ),
          child: Column(
            children: [
              ValueListenableBuilder(
                valueListenable: desktop.window.mode,
                builder: (context, mode, bar) =>
                    mode == .compact ? const SizedBox.shrink() : bar!,
                child: WindowTitleBar(window: desktop.window),
              ),
              Expanded(
                child: DesktopBridge(desktop: desktop, child: child),
              ),
            ],
          ),
        );
}
