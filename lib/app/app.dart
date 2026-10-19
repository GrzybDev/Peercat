import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_theme.dart';
import 'package:peercat/app/window_title_bar.dart';
import 'package:peercat/features/integration/integration_page.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';

/// The root widget of Peercat.
class PeercatApp extends ConsumerWidget {
  /// Creates the root widget.
  const new({super.key});

  // Built once: rebuilt themes never compare equal, and every change of the
  // theme animates the whole app.
  static final ThemeData _theme = PeercatTheme.light();
  static final ThemeData _darkTheme = PeercatTheme.dark();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktop = ref.watch(desktopServicesProvider);

    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      // The generated list brings the SDK's Material localisations, which the
      // material_ui widgets do not read.
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: _theme,
      darkTheme: _darkTheme,
      builder: desktop == null
          ? null
          : (context, child) => Column(
              children: [
                WindowTitleBar(window: desktop.window),
                Expanded(child: child!),
              ],
            ),
      home: const IntegrationPage(),
    );
  }
}
