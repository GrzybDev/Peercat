import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/domain/server.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

void main() {
  testWidgets('a server that never answered shows no connection instead of '
      'connecting between the attempts, and when the next one is, until it '
      'answers', (tester) async {
    final nas = FakeClient()..connectFailure = const TimedOut();
    final container = await pumpPeercat(
      tester,
      profiles: [
        ServerProfile(
          id: 'nas',
          name: 'NAS',
          connection: TransmissionConnection(
            addresses: [Uri.parse('http://nas.example:9091/transmission/rpc')],
          ),
        ),
      ],
      factory: FakeClientFactory({'nas': nas}),
    );
    container.read(routerProvider).go('/servers');
    await tester.pumpAndSettle();
    expect(find.text('No connection'), findsOneWidget);
    expect(find.text('Connecting…'), findsNothing);
    container.read(routerProvider).go('/server/nas');
    await tester.pumpAndSettle();
    expect(find.text('NAS does not answer'), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'^next try in \d+\ss$')),
      findsOneWidget,
    );

    container.read(routerProvider).go('/servers');
    nas.connectFailure = null;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsOneWidget);
  });
}
