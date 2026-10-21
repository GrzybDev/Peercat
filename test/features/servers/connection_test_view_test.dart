import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_theme.dart';
import 'package:peercat/clients/http/connection_probe.dart';
import 'package:peercat/features/servers/connection_test.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/l10n/app_localizations.dart';

import 'support/device_ladder.dart';

void main() {
  Future<void> pumpLadder(
    WidgetTester tester,
    ConnectionTest test, {
    String locale = 'en',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: PeercatTheme.light(),
        locale: Locale(locale),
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
    await tester.pumpAndSettle();
  }

  Future<ConnectionTest> ranLadder(
    WidgetTester tester, {
    required List<(String, int)> offered,
    Set<String> reachable = const {},
  }) async {
    final test = (await tester.runAsync(() async {
      final test = await deviceLadder(offered: offered, reachable: reachable);
      await test.run();
      return test;
    }))!;
    addTearDown(test.dispose);
    return test;
  }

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

    await pumpLadder(tester, test, locale: 'pl');

    expect(
      find.textContaining('CN=seedbox.example.net · ważny do 14.01.2027'),
      findsOneWidget,
    );
  });

  group('the direct connection of a My.JDownloader device', () {
    testWidgets('goes straight to JDownloader through the address in the LAN '
        'that answers, and tells each offered address apart', (tester) async {
      final test = await ranLadder(
        tester,
        offered: [
          ('192.168.1.30', 3128),
          ('203.0.113.7', 3128),
          ('172.17.0.2', 3128),
        ],
        reachable: {'http://192.168.1.30:3128'},
      );

      await pumpLadder(tester, test);

      expect(
        [
          for (final title in tester.widgetList<Text>(
            find.descendant(
              of: find.byType(ConnectionTestView),
              matching: find.byType(Text),
            ),
          ))
            if (const {
              'My.JDownloader account',
              'Device',
              'Direct connection',
              'Version',
            }.contains(title.data))
              title.data,
        ],
        ['My.JDownloader account', 'Device', 'Direct connection', 'Version'],
      );
      expect(find.textContaining(RegExp(r'^Signed in · \d+ ms$')), findsOne);
      expect(find.text('JDownloader@desk · online'), findsOne);
      expect(
        find.text(
          'Data goes straight to JDownloader in this network, bypassing the '
          'My.JDownloader server.',
        ),
        findsOne,
      );
      expect(find.byIcon(Symbols.bolt_rounded), findsOne);
      for (final (route, address, result) in [
        ('LAN', '192.168.1.30:3128', RegExp(r'^answers · \d+\u00a0ms$')),
        ('Internet', '203.0.113.7:3128', RegExp(r'^does not answer$')),
        ('Container', '172.17.0.2:3128', RegExp(r'^unreachable from here$')),
      ]) {
        final row = find.ancestor(
          of: find.text(address),
          matching: find.byType(Row),
        );
        expect(
          find.descendant(of: row.first, matching: find.text(route)),
          findsOne,
          reason: address,
        );
        expect(
          find.descendant(of: row.first, matching: find.textContaining(result)),
          findsOne,
          reason: address,
        );
      }
      expect(
        find.text('JDownloader 2 $coreRevision · directly through LAN'),
        findsOne,
      );
      expect(find.textContaining('LAN_WAN'), findsNothing);
    });

    testWidgets('goes through My.JDownloader without an error when the device '
        'offers nothing', (tester) async {
      final test = await ranLadder(tester, offered: const []);

      await pumpLadder(tester, test);

      expect(
        find.text(
          'None: JDownloader offers no direct connection. Data goes through '
          'the My.JDownloader server, encrypted as always.',
        ),
        findsOne,
      );
      expect(find.byIcon(Symbols.cloud_rounded), findsOne);
      expect(find.byIcon(Symbols.close_rounded), findsNothing);
      expect(find.text('LAN'), findsNothing);
      expect(
        find.text(
          'JDownloader 2 $coreRevision · through the My.JDownloader server',
        ),
        findsOne,
      );
      expect(find.textContaining('NONE'), findsNothing);
    });

    testWidgets('goes through My.JDownloader without an error when no offered '
        'address answers, listing each', (tester) async {
      final test = await ranLadder(
        tester,
        offered: [
          ('192.168.1.30', 3128),
          ('127.0.0.1', 3129),
          ('fd00::10', 3128),
        ],
      );

      await pumpLadder(tester, test);

      expect(
        find.text(
          'None: the addresses JDownloader offers do not answer from here. '
          'Data goes through the My.JDownloader server, encrypted as always.',
        ),
        findsOne,
      );
      expect(find.byIcon(Symbols.cloud_rounded), findsOne);
      expect(find.byIcon(Symbols.close_rounded), findsNothing);
      expect(find.text('192.168.1.30:3128'), findsOne);
      expect(find.text('[fd00::10]:3128'), findsOne);
      expect(find.text('does not answer'), findsNWidgets(2));
      expect(find.text('Container'), findsOne);
      expect(find.text('unreachable from here'), findsOne);
      expect(
        find.text(
          'JDownloader 2 $coreRevision · through the My.JDownloader server',
        ),
        findsOne,
      );
    });

    testWidgets('reads in Polish as an impersonal sentence with the route of '
        'each address', (tester) async {
      final test = await ranLadder(
        tester,
        offered: [('192.168.1.30', 3128), ('172.17.0.2', 3128)],
        reachable: {'http://192.168.1.30:3128'},
      );

      await pumpLadder(tester, test, locale: 'pl');

      expect(find.text('Połączenie bezpośrednie'), findsOne);
      expect(
        find.text(
          'Dane idą prosto do JDownloadera w tej sieci, z pominięciem serwera '
          'My.JDownloader.',
        ),
        findsOne,
      );
      expect(
        find.textContaining(RegExp(r'^odpowiada · \d+\u00a0ms$')),
        findsOne,
      );
      expect(find.text('Kontener'), findsOne);
      expect(find.text('niedostępny stąd'), findsOne);
      expect(
        find.text('JDownloader 2 $coreRevision · bezpośrednio przez LAN'),
        findsOne,
      );
    });
  });
}
