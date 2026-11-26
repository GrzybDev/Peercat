import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart' show DragToResizeArea;
import 'package:peercat/app/desktop_bridge.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/router.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/peercat_theme.dart';
import 'package:peercat/app/window_title_bar.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/features/add/clipboard_suggestion.dart';
import 'package:peercat/features/add/drop_zone.dart';
import 'package:peercat/features/add/intake_listener.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';
import 'package:peercat_ads/peercat_ads.dart';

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
        ...adLocalizationsDelegates,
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
      builder: (context, child) => _HoldSize(
        child: _UntilShown(
          desktop: desktop,
          child: ValueListenableBuilder(
            valueListenable: visibility,
            builder: (context, visible, child) =>
                TickerMode(enabled: visible, child: child!),
            child: IntakeListener(
              child: ClipboardSuggestion(
                // The title bar stays above the drop overlay.
                child: _framed(_droppable(child!), desktop),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Only desktops take drops. The check of the platform the app runs on
  // leaves nativeapi's drop target out of the Android build, whose AOT
  // compiler rejects its types.
  static Widget _droppable(Widget child) =>
      Platform.isWindows || Platform.isLinux
      ? switch (defaultTargetPlatform) {
          .windows || .linux => DropZone(child: child),
          _ => child,
        }
      : child;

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
          child: _resizable(
            desktop,
            Column(
              children: [
                if (desktop.window.ownFrame)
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
          ),
        );

  // Without the system's frame a Linux window has no border to resize it
  // by; Windows keeps its own resize border.
  static Widget _resizable(DesktopServices desktop, Widget child) =>
      defaultTargetPlatform == .linux && desktop.window.ownFrame
      ? DragToResizeArea(child: child)
      : child;
}

/// Keeps the app laid out at the window's last size while the window has
/// none: hidden in the tray, its view shrinks to 0x0 so the engine stops
/// drawing, and the screens should neither switch to a phone layout nor lay
/// themselves out again.
class _HoldSize extends StatefulWidget {
  const new({required this.child});

  final Widget child;

  @override
  State<_HoldSize> createState() => _HoldSizeState();
}

class _HoldSizeState extends State<_HoldSize> {
  Size? _last;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size.isEmpty ? _last ?? media.size : media.size;
    _last = size;
    // The same widgets either way, so nothing below is built anew.
    return OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: size.width,
      maxWidth: size.width,
      minHeight: size.height,
      maxHeight: size.height,
      child: MediaQuery(
        data: media.copyWith(size: size),
        child: AppLayoutScope(
          layout: AppLayout.forWidth(size.width),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Started in the tray, Peercat draws its background only until the user
/// opens it: no screen is built, laid out or kept in memory meanwhile.
class _UntilShown extends StatelessWidget {
  const new({required this.desktop, required this.child});

  final DesktopServices? desktop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shownOnce = desktop?.window.shownOnce;
    if (shownOnce == null) return child;
    return ValueListenableBuilder(
      valueListenable: shownOnce,
      builder: (context, shown, child) =>
          shown ? child! : ColoredBox(color: PeercatColors.of(context).bg),
      child: child,
    );
  }
}
