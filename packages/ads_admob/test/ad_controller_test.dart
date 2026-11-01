import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat_ads/src/ad_controller.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _FakeAds implements AdBackend {
  new({this.allowed = true, this.reward = RewardOutcome.earned});

  final bool allowed;
  final RewardOutcome reward;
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

  @override
  Future<RewardOutcome> showRewarded(String unit) async {
    calls.add('rewarded');
    return reward;
  }
}

void main() {
  final now = DateTime(2026, 11, 2, 15, 42);
  late DateTime clock;

  ProviderContainer container(_FakeAds ads) {
    final container = ProviderContainer(
      overrides: [
        adBackendProvider.overrideWithValue(ads),
        adClockProvider.overrideWithValue(() => clock),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  setUp(() {
    clock = now;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('consent is asked once per launch, and a watched rewarded ad hides ads '
      'for a day, also after a restart', () async {
    final ads = _FakeAds();
    final first = container(ads);
    final controller = first.read(adControllerProvider.notifier);

    await Future.wait([controller.start(), controller.start()]);
    expect(ads.calls, ['consent', 'start']);
    expect(first.read(adControllerProvider).ready, isTrue);
    expect(await first.read(adPrivacyChoicesProvider.future), isTrue);

    expect(await controller.hideForADay('unit'), RewardOutcome.earned);
    expect(ads.calls, ['consent', 'start', 'rewarded']);

    // Reading the state starts loading the stored day without ads.
    final restarted = container(_FakeAds())..read(adControllerProvider);
    await pumpEventQueue();
    final state = restarted.read(adControllerProvider);
    expect(state.hiddenUntil, now.add(const Duration(hours: 24)));
    expect(state.hiddenAt(now.add(const Duration(hours: 23))), isTrue);
    expect(
      state.hiddenAt(now.add(const Duration(hours: 24, seconds: 1))),
      isFalse,
    );
  });

  test('without consent nothing starts and no rewarded ad is shown', () async {
    final ads = _FakeAds(allowed: false);
    final controller = container(ads).read(adControllerProvider.notifier);

    expect(await controller.hideForADay('unit'), RewardOutcome.unavailable);
    expect(ads.calls, ['consent']);
  });

  test('a rewarded ad closed early hides nothing', () async {
    final ads = _FakeAds(reward: RewardOutcome.closed);
    final ref = container(ads);

    expect(
      await ref.read(adControllerProvider.notifier).hideForADay('unit'),
      RewardOutcome.closed,
    );
    expect(ref.read(adControllerProvider).hiddenUntil, isNull);
  });
}
