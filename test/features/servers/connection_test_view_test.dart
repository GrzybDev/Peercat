import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_theme.dart';
import 'package:peercat/clients/http/connection_probe.dart';
import 'package:peercat/features/servers/connection_test.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/l10n/app_localizations.dart';

void main() {
  testWidgets('in Polish a self-signed certificate is valid in the '
      'masculine, unlike an account', (tester) async {
    final test =
        ConnectionTest(
            address: Uri.parse('https://seedbox.example.net:9091/'),
            connect: (_) => throw StateError('The test does not sign in'),
          )
          ..certificate = CertificateFacts(
            sha256: 'ab' * 32,
            subject: 'CN=seedbox.example.net',
            issuer: 'CN=seedbox.example.net',
            validUntil: DateTime(2027, 1, 14, 12),
            trusted: false,
          )
          ..results[ProbeStep.tls] = const ProbeResult(status: .waiting);
    addTearDown(test.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: PeercatTheme.light(),
        locale: const Locale('pl'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ConnectionTestView(test: test, onCancel: () {}),
          ),
        ),
      ),
    );

    expect(
      find.textContaining('CN=seedbox.example.net · ważny do 14.01.2027'),
      findsOneWidget,
    );
  });
}
