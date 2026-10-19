import 'package:material_ui/material_ui.dart';
import 'package:peercat/features/integration/integration_page.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The root widget of Peercat.
class PeercatApp extends StatelessWidget {
  /// Creates the root widget.
  const new({super.key});

  static const _seed = Color(0xFF2B4EE6);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      // The generated list brings the SDK's Material localisations, which the
      // material_ui widgets do not read.
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(colorSchemeSeed: _seed),
      darkTheme: ThemeData(colorSchemeSeed: _seed, brightness: .dark),
      home: const IntegrationPage(),
    );
  }
}
