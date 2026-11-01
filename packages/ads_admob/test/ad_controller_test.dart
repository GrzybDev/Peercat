import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat_ads/src/ad_controller.dart';

class _FakeAds implements AdBackend {
  new({this.allowed = true});

  final bool allowed;
  final calls = <String>[];

  @override
  Future<bool> gatherConsent() async {
    calls.add('consent');
    return allowed;
  }

  @override
  Future<void> start() async => calls.add('start');

  @override
  Future<bool> privacyChoicesRequired() async => true;

  @override
  Future<void> showPrivacyChoices() async => calls.add('privacy');
}

void main() {
  ProviderContainer container(_FakeAds ads) {
    final container = ProviderContainer(
      overrides: [adBackendProvider.overrideWithValue(ads)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('consent is asked once per launch before the SDK starts', () async {
    final ads = _FakeAds();
    final ref = container(ads);
    final controller = ref.read(adControllerProvider.notifier);

    await Future.wait([controller.start(), controller.start()]);

    expect(ads.calls, ['consent', 'start']);
    expect(ref.read(adControllerProvider).ready, isTrue);
    expect(await ref.read(adPrivacyChoicesProvider.future), isTrue);
  });

  test('without consent the SDK never starts', () async {
    final ads = _FakeAds(allowed: false);
    final ref = container(ads);

    await ref.read(adControllerProvider.notifier).start();

    expect(ads.calls, ['consent']);
    expect(ref.read(adControllerProvider).ready, isFalse);
  });
}
