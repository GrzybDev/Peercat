import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/clients/download_client.dart';

void main() {
  testWidgets('builds a provider that fails once instead of retrying it', (
    tester,
  ) async {
    var builds = 0;
    final signIn = FutureProvider<void>((ref) async {
      builds++;
      throw const Unauthorized();
    });
    final container = createAppContainer();
    addTearDown(container.dispose);

    container.listen(signIn, (_, _) {});
    await tester.pump(const Duration(minutes: 1));

    expect(builds, 1);
    expect(
      container.read(signIn),
      isA<AsyncError<void>>()
          .having((state) => state.error, 'error', isA<Unauthorized>())
          .having((state) => state.retrying, 'retrying', isFalse),
    );
  });
}
