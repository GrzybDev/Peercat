import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';

import '../features/sessions/fake_client.dart';
import '../support/app_harness.dart';

void main() {
  testWidgets('a window hidden to a 0x0 view keeps its desktop layout and '
      'the state of its screens', (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpPeercat(tester, factory: FakeClientFactory({}));
    await tester.pumpAndSettle();
    AppLayout layout() =>
        AppLayout.of(tester.element(find.byType(Scaffold).first));
    final scaffold = tester.state(find.byType(Scaffold).first);
    expect(layout(), AppLayout.wide);

    tester.view.physicalSize = Size.zero;
    await tester.pump();

    expect(layout(), AppLayout.wide, reason: 'no phone layout while hidden');
    expect(tester.state(find.byType(Scaffold).first), same(scaffold));
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1440, 900);
    await tester.pump();

    expect(tester.state(find.byType(Scaffold).first), same(scaffold));
  });
}
