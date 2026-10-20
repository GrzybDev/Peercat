import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/platform/desktop/system_motion.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.grzyb.peercat/motion');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('reads the Windows setting at start and follows its changes', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'reduced' ? true : null,
    );
    final motion = SystemMotion()..start();
    await pumpEventQueue();
    expect(motion.reduced.value, isTrue);

    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('changed', false)),
      (_) {},
    );
    expect(motion.reduced.value, isFalse);
  });
}
