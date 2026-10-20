import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/platform/system_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.grzyb.peercat/system');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<List<String>> held;
  late List<List<String>> received;
  late Map<String, Object?> settings;

  Future<void> send(String method, Object? arguments) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, arguments)),
        (_) {},
      );

  setUp(() {
    held = [];
    received = [];
    settings = {'reducedMotion': false, 'darkTaskbar': true};
    // Like the runner: launches wait until Dart says it is ready.
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'ready':
          for (final arguments in held) {
            await send('launch', arguments);
          }
          held.clear();
        case 'settings':
          return settings;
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

    await SystemChannel().receiveLaunches(received.add);

    expect(received, [
      ['magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567'],
      [r'C:\Users\Example\Downloads\Some Linux.torrent'],
    ]);
  });

  test('passes on the arguments of each later launch as they came', () async {
    await SystemChannel().receiveLaunches(received.add);

    await send('launch', [
      r'D:\Downloads\Zażółć gęślą jaźń\film (2026).torrent',
      'magnet:?xt=urn:btih:abc&dn=Whisker OS 26.04&tr=udp://tracker.example:1337',
    ]);
    await send('launch', <String>[]);

    expect(received, [
      [
        r'D:\Downloads\Zażółć gęślą jaźń\film (2026).torrent',
        'magnet:?xt=urn:btih:abc&dn=Whisker OS 26.04&tr=udp://tracker.example:1337',
      ],
      <String>[],
    ]);
  });

  test('reads the system settings at start and follows changes', () async {
    settings = {'reducedMotion': true, 'darkTaskbar': false};
    final system = SystemChannel()..followSettings();
    await pumpEventQueue();

    expect(system.reducedMotion.value, isTrue);
    expect(system.darkTaskbar.value, isFalse);

    await send('settings', {'reducedMotion': false, 'darkTaskbar': true});

    expect(system.reducedMotion.value, isFalse);
    expect(system.darkTaskbar.value, isTrue);
  });

  test('tells whether the window can draw its own frame', () async {
    final system = SystemChannel();
    expect(system.ownFrame, isTrue);

    settings = {'ownFrame': false};
    await system.readSettings();

    expect(system.ownFrame, isFalse);
  });

  test('keeps receiving launches after it starts following settings', () async {
    final system = SystemChannel();
    await system.receiveLaunches(received.add);
    system.followSettings();
    await pumpEventQueue();

    await send('launch', ['magnet:?xt=urn:btih:abc']);

    expect(received, [
      ['magnet:?xt=urn:btih:abc'],
    ]);
  });
}
