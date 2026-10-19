import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/platform/desktop/single_instance.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.grzyb.peercat/single_instance');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<List<String>> held;
  late List<List<String>> received;

  Future<void> launch(List<String> arguments) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('launch', arguments)),
        (_) {},
      );

  setUp(() {
    held = [];
    received = [];
    // Like the runner: launches wait until Dart says it is ready.
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'ready') {
        for (final arguments in held) {
          await launch(arguments);
        }
        held.clear();
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    channel.setMethodCallHandler(null);
  });

  test('receives the launches that arrived while Peercat started', () async {
    held = [
      ['magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567'],
      [r'C:\Users\Example\Downloads\Some Linux.torrent'],
    ];

    await SingleInstance().listen(received.add);

    expect(received, [
      ['magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567'],
      [r'C:\Users\Example\Downloads\Some Linux.torrent'],
    ]);
  });

  test('passes on the arguments of each later launch as they came', () async {
    await SingleInstance().listen(received.add);

    await launch([
      r'D:\Downloads\Zażółć gęślą jaźń\film (2026).torrent',
      'magnet:?xt=urn:btih:abc&dn=Whisker OS 26.04&tr=udp://tracker.example:1337',
    ]);
    await launch([]);

    expect(received, [
      [
        r'D:\Downloads\Zażółć gęślą jaźń\film (2026).torrent',
        'magnet:?xt=urn:btih:abc&dn=Whisker OS 26.04&tr=udp://tracker.example:1337',
      ],
      <String>[],
    ]);
  });
}
