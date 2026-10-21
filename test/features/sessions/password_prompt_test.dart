import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/client_factory.dart';
import 'package:peercat/features/sessions/session.dart';

import '../../support/app_harness.dart';
import 'fake_client.dart';

final _computer = ServerProfile(
  id: 'computer',
  name: 'Computer',
  color: .raspberry,
  askForPassword: true,
  connection: TransmissionConnection(
    addresses: [Uri.parse('http://192.168.1.30:9091/transmission/rpc')],
    username: 'admin',
  ),
);

/// A server whose connect waits while [gate] is open.
final class _Gated extends FakeClient {
  /// Holds the connect until it completes.
  Completer<void>? gate;

  @override
  Future<ServerInfo> connect() async {
    await gate?.future;
    return await super.connect();
  }
}

/// A server that asks for a password typed for the session and takes only
/// [right], unless it fails with [failure].
final class _Asking implements ClientFactory {
  new(this.client, {required this.right});

  /// The server's client.
  final _Gated client;

  /// The password the server takes.
  final String right;

  /// What connecting fails with whatever the password.
  ClientFailure? failure;

  /// The passwords typed so far.
  final typed = <String>[];

  @override
  Future<DownloadClient> create(
    ServerProfile profile, {
    String? password,
    RouteListener? onRoute,
  }) async {
    if (password == null) throw const PasswordNeeded();
    typed.add(password);
    client.connectFailure =
        failure ?? (password == right ? null : const Unauthorized());
    return client;
  }
}

void main() {
  final dialog = find.byType(AlertDialog);
  final field = find.descendant(of: dialog, matching: find.byType(TextField));

  for (final (layout, size) in [
    ('phone', const Size(412, 892)),
    ('desktop', const Size(1000, 760)),
  ]) {
    testWidgets('on a $layout a server that asks for its password at each '
        'connection waits on its card, keeps the dialog open for a refused '
        'password and connects with the right one', (tester) async {
      tester.view
        ..physicalSize = size * 3
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final factory = _Asking(_Gated(), right: 'secret');
      final container = await pumpPeercat(
        tester,
        profiles: [_computer],
        factory: factory,
      );
      await tester.pumpAndSettle();

      expect(find.text('Transmission · 192.168.1.30:9091'), findsOneWidget);
      expect(
        find.text('The password is entered at each connection'),
        findsOneWidget,
      );
      expect(find.text('Enter the password'), findsOneWidget);

      await tester.ensureVisible(find.text('Password needed'));
      await tester.tap(find.text('Password needed'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: dialog,
          matching: find.text('Password for Computer'),
        ),
        findsOneWidget,
      );
      expect(find.text('admin · 192.168.1.30:9091'), findsOneWidget);

      await tester.enterText(field, 'wrong');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(dialog, findsOneWidget);
      expect(
        find.text('The server refused the user name or password'),
        findsOneWidget,
      );
      expect(
        container.read(sessionProvider('computer')).phase,
        SessionPhase.needsPassword,
      );

      factory.client.gate = Completer();
      await tester.enterText(field, 'secret');
      await tester.tap(find.text('Connect'));
      await tester.pump();

      expect(
        find.descendant(
          of: dialog,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(
        find.text('The server refused the user name or password'),
        findsNothing,
      );

      factory.client.gate!.complete();
      await tester.pumpAndSettle();

      expect(dialog, findsNothing);
      expect(find.text('Password needed'), findsNothing);
      expect(
        container.read(sessionProvider('computer')).phase,
        SessionPhase.connected,
      );
      expect(factory.typed, ['wrong', 'secret']);
    });
  }

  testWidgets('the list of servers offers the password too, and cancelling '
      'leaves the server waiting for it', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final factory = _Asking(_Gated(), right: 'secret');
    final container = await pumpPeercat(
      tester,
      profiles: [_computer],
      factory: factory,
    );
    container.read(routerProvider).go('/servers');
    await tester.pumpAndSettle();

    expect(find.text('Password needed'), findsOneWidget);
    await tester.tap(find.text('Enter the password'));
    await tester.pumpAndSettle();
    expect(find.text('Password for Computer'), findsOneWidget);

    await tester.enterText(field, 'secret');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(dialog, findsNothing);
    expect(factory.typed, isEmpty);
    expect(find.text('Password needed'), findsOneWidget);
  });

  testWidgets('a server that does not answer once the password is typed '
      'says why in the dialog, which stays open until the session gets '
      'through with that password by itself', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final factory = _Asking(_Gated(), right: 'secret')
      ..failure = const TimedOut();
    await pumpPeercat(tester, profiles: [_computer], factory: factory);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Enter the password'));
    await tester.tap(find.text('Enter the password'));
    await tester.pumpAndSettle();
    await tester.enterText(field, 'secret');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(dialog, findsOneWidget);
    expect(find.text('The server did not answer in time'), findsOneWidget);

    factory.failure = null;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(dialog, findsNothing);
    expect(factory.typed, ['secret', 'secret']);
    expect(find.text('Password needed'), findsNothing);
  });
}
