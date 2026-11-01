import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How a rewarded ad ended.
enum RewardOutcome {
  /// It was watched to the end; ads are hidden for a day.
  earned,

  /// It was closed before the reward.
  closed,

  /// No ad could be loaded.
  unavailable,
}

/// The calls into Google's SDKs, behind a seam for tests.
abstract interface class AdBackend {
  /// Updates the consent information and shows the consent form where the
  /// law requires it.
  ///
  /// Returns whether ads may be requested.
  Future<bool> gatherConsent();

  /// Starts the ads SDK.
  Future<void> start();

  /// Whether the privacy choices must stay reachable in the settings; it
  /// asks Google for the consent status but never shows a form.
  Future<bool> privacyChoicesRequired();

  /// Shows Google's form of privacy choices.
  Future<void> showPrivacyChoices();

  /// Loads and shows a rewarded ad.
  ///
  /// [unit] the ad unit.
  Future<RewardOutcome> showRewarded(String unit);
}

/// What the ads may do now.
@immutable
class AdState {
  /// Creates the state.
  ///
  /// [ready] whether consent is settled and ads may load.
  /// [hiddenUntil] when ads hidden by a rewarded ad come back.
  const new({this.ready = false, this.hiddenUntil});

  /// Whether consent is settled and ads may load.
  final bool ready;

  /// When ads hidden by a rewarded ad come back, if they were hidden.
  final DateTime? hiddenUntil;

  /// Whether ads are hidden at [now].
  ///
  /// [now] the moment asked about.
  bool hiddenAt(DateTime now) => hiddenUntil?.isAfter(now) ?? false;
}

/// Google's SDKs.
final adBackendProvider = Provider<AdBackend>((ref) => _GoogleAds());

/// The clock that spaces out the loads of ads and decides when hidden ads
/// come back.
final adClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Whether the settings offer Google's privacy choices; it shows no consent
/// form, so the row is there also while ads are hidden.
final adPrivacyChoicesProvider = FutureProvider<bool>(
  (ref) => ref.watch(adBackendProvider).privacyChoicesRequired(),
);

/// Consent, the start of the SDK and the day without ads.
final adControllerProvider = NotifierProvider<AdController, AdState>(
  AdController.new,
);

/// Settles consent and starts the SDK once per launch, and hides ads for a
/// day after a rewarded ad.
class AdController extends Notifier<AdState> {
  static const _hiddenKey = 'adsHiddenUntil';
  static const _hiddenFor = Duration(hours: 24);

  Future<void>? _starting;

  @override
  AdState build() {
    unawaited(_readHidden());
    return const AdState();
  }

  Future<void> _readHidden() async {
    final millis = await SharedPreferencesAsync().getInt(_hiddenKey);
    if (millis == null) return;
    state = AdState(
      ready: state.ready,
      hiddenUntil: DateTime.fromMillisecondsSinceEpoch(millis),
    );
  }

  /// Settles consent and starts the SDK, once per launch; nothing of the
  /// SDKs runs before a place for an ad first asks for it.
  Future<void> start() => _starting ??= _start();

  Future<void> _start() async {
    final backend = ref.read(adBackendProvider);
    final allowed = await backend.gatherConsent();
    // A first consent can change whether the choices are needed.
    ref.invalidate(adPrivacyChoicesProvider);
    if (allowed) await backend.start();
    state = AdState(ready: allowed, hiddenUntil: state.hiddenUntil);
  }

  /// Shows a rewarded ad and, once it was watched, hides ads for a day.
  ///
  /// [unit] the rewarded ad unit.
  Future<RewardOutcome> hideForADay(String unit) async {
    await start();
    if (!state.ready) return .unavailable;
    final outcome = await ref.read(adBackendProvider).showRewarded(unit);
    if (outcome == .earned) {
      final until = ref.read(adClockProvider)().add(_hiddenFor);
      await SharedPreferencesAsync().setInt(
        _hiddenKey,
        until.millisecondsSinceEpoch,
      );
      state = AdState(ready: state.ready, hiddenUntil: until);
    }
    return outcome;
  }

  /// Shows Google's form of privacy choices.
  Future<void> showPrivacyChoices() =>
      ref.read(adBackendProvider).showPrivacyChoices();
}

class _GoogleAds implements AdBackend {
  Future<void>? _updated;

  // UMP knows nothing of the stored consent in a launch before this update.
  Future<void> _updateConsentInfo() => _updated ??= () {
    final updated = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      updated.complete,
      // Without fresh information the consent from an earlier launch, if
      // any, still decides.
      (_) => updated.complete(),
    );
    return updated.future;
  }();

  @override
  Future<bool> gatherConsent() async {
    await _updateConsentInfo();
    final shown = Completer<void>();
    await ConsentForm.loadAndShowConsentFormIfRequired((_) => shown.complete());
    await shown.future;
    return await ConsentInformation.instance.canRequestAds();
  }

  @override
  Future<void> start() => MobileAds.instance.initialize();

  @override
  Future<bool> privacyChoicesRequired() async {
    await _updateConsentInfo();
    return await ConsentInformation.instance
            .getPrivacyOptionsRequirementStatus() ==
        PrivacyOptionsRequirementStatus.required;
  }

  @override
  Future<void> showPrivacyChoices() {
    final closed = Completer<void>();
    unawaited(ConsentForm.showPrivacyOptionsForm((_) => closed.complete()));
    return closed.future;
  }

  @override
  Future<RewardOutcome> showRewarded(String unit) {
    final outcome = Completer<RewardOutcome>();
    var earned = false;
    unawaited(
      RewardedAd.load(
        adUnitId: unit,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            ad.fullScreenContentCallback = FullScreenContentCallback(
              onAdDismissedFullScreenContent: (ad) {
                unawaited(ad.dispose());
                outcome.complete(earned ? .earned : .closed);
              },
              onAdFailedToShowFullScreenContent: (ad, _) {
                unawaited(ad.dispose());
                outcome.complete(.unavailable);
              },
            );
            unawaited(ad.show(onUserEarnedReward: (_, _) => earned = true));
          },
          onAdFailedToLoad: (_) => outcome.complete(.unavailable),
        ),
      ),
    );
    return outcome.future;
  }
}
