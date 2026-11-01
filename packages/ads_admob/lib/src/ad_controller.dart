import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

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
}

/// What the ads may do now.
@immutable
class AdState {
  /// Creates the state.
  ///
  /// [ready] whether consent is settled and ads may load.
  const new({this.ready = false});

  /// Whether consent is settled and ads may load.
  final bool ready;
}

/// Google's SDKs.
final adBackendProvider = Provider<AdBackend>((ref) => _GoogleAds());

/// The clock that spaces out the loads of ads.
final adClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Whether the settings offer Google's privacy choices; it shows no consent
/// form.
final adPrivacyChoicesProvider = FutureProvider<bool>(
  (ref) => ref.watch(adBackendProvider).privacyChoicesRequired(),
);

/// Consent and the start of the SDK.
final adControllerProvider = NotifierProvider<AdController, AdState>(
  AdController.new,
);

/// Settles consent and starts the SDK once per launch.
class AdController extends Notifier<AdState> {
  Future<void>? _starting;

  @override
  AdState build() => const AdState();

  /// Settles consent and starts the SDK, once per launch; nothing of the
  /// SDKs runs before a place for an ad first asks for it.
  Future<void> start() => _starting ??= _start();

  Future<void> _start() async {
    final backend = ref.read(adBackendProvider);
    final allowed = await backend.gatherConsent();
    // A first consent can change whether the choices are needed.
    ref.invalidate(adPrivacyChoicesProvider);
    if (allowed) await backend.start();
    state = AdState(ready: allowed);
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
}
