import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat_ads/l10n/ad_localizations.dart';
import 'package:peercat_ads/src/ad_controller.dart';
import 'package:peercat_ads/src/ad_settings.dart';
import 'package:peercat_ads/src/ad_units.dart';

/// A screen with a place for an ad.
enum AdPlacement {
  /// The dashboard, under its speed and attention sections.
  dashboard,

  /// The end of the statistics.
  stats,

  /// The end of one server's statistics.
  serverStats,
}

/// The place for an ad on a screen: a native card drawn in the app's colours,
/// or an inline banner when no native ad comes. It exists only while the
/// screen is shown, loads once the place is in view and settled, and stays
/// empty while ads are hidden.
class AdSlot extends ConsumerStatefulWidget {
  /// Creates the place.
  ///
  /// [placement] the screen it is on.
  const new({required this.placement, super.key});

  /// The screen the place is on.
  final AdPlacement placement;

  @override
  ConsumerState<AdSlot> createState() => _AdSlotState();
}

class _AdSlotState extends ConsumerState<AdSlot> {
  // The first ad view stalls Flutter's frames, which run on Android's main
  // thread, so the first ad waits for the start screen to settle.
  static const _settle = Duration(seconds: 3);
  // AdMob refreshes only banners itself; native ads reload here.
  static const _reload = Duration(seconds: 60);
  // An ad never appears under a finger that is about to tap.
  static const _quiet = Duration(seconds: 1);
  static const _cardHeight = 180.0;
  static const _bannerMaxHeight = 100;

  static Stopwatch? _sinceFirstSlot;
  static final _lastLoad = <AdPlacement, DateTime>{};
  static DateTime? _lastPointer;

  AdWithView? _ad;
  Size? _bannerSize;
  Timer? _timer;
  Timer? _quietTimer;
  ScrollableState? _scrollable;
  var _active = false;
  var _due = false;
  var _loading = false;
  Object? _look;

  @override
  void initState() {
    super.initState();
    if (_sinceFirstSlot == null) {
      _sinceFirstSlot = Stopwatch()..start();
      GestureBinding.instance.pointerRouter.addGlobalRoute(
        (_) => _lastPointer = DateTime.now(),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scrollable?.position.isScrollingNotifier.removeListener(_onScroll);
    _scrollable = Scrollable.maybeOf(context);
    _scrollable?.position.isScrollingNotifier.addListener(_onScroll);
    final active = TickerMode.valuesOf(context).enabled;
    final look = _lookOf(context);
    if (active != _active) {
      _active = active;
      _drop();
      _schedule();
    } else if (look != _look && _ad is NativeAd) {
      // A theme change, pure black included, needs a card in the new colours.
      _drop();
      _schedule(now: true);
    }
  }

  @override
  void dispose() {
    _scrollable?.position.isScrollingNotifier.removeListener(_onScroll);
    _timer?.cancel();
    _quietTimer?.cancel();
    unawaited(_ad?.dispose());
    super.dispose();
  }

  Object _lookOf(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Object.hash(
      colors.surface,
      colors.outlineVariant,
      colors.onSurface,
      colors.onSurfaceVariant,
      colors.surfaceContainerHigh,
    );
  }

  /// Drops the ad on screen; the caller rebuilds.
  void _drop() {
    _timer?.cancel();
    _quietTimer?.cancel();
    _due = false;
    final old = _ad;
    _ad = null;
    // The platform view leaves the tree in the next frame; the ad goes after.
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  void _schedule({bool now = false}) {
    _timer?.cancel();
    if (!_active) return;
    final clock = ref.read(adClockProvider)();
    final last = _lastLoad[widget.placement];
    final hidden = ref.read(adControllerProvider).hiddenUntil;
    final waits = [
      _settle - _sinceFirstSlot!.elapsed,
      if (!now && last != null) last.add(_reload).difference(clock),
      if (hidden != null) hidden.difference(clock),
    ];
    final wait = waits.reduce((a, b) => a > b ? a : b);
    _timer = Timer(wait.isNegative ? Duration.zero : wait, () {
      _due = true;
      unawaited(_load());
    });
  }

  void _onScroll() {
    if (_due && !(_scrollable?.position.isScrollingNotifier.value ?? false)) {
      unawaited(_load());
    }
  }

  bool _inView() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return false;
    final view = _scrollable?.context.findRenderObject();
    if (view is! RenderBox) return true;
    // At least half of a card must fit where it would appear.
    final top = box.localToGlobal(Offset.zero, ancestor: view).dy;
    return top > -_cardHeight / 2 && top < view.size.height - _cardHeight / 2;
  }

  Future<void> _load() async {
    if (!mounted || !_active || _loading) return;
    if ((_scrollable?.position.isScrollingNotifier.value ?? false) ||
        !_inView()) {
      return;
    }
    _due = false;
    _loading = true;
    await ref.read(adControllerProvider.notifier).start();
    final state = ref.read(adControllerProvider);
    final clock = ref.read(adClockProvider)();
    if (!mounted || !_active || !state.ready || state.hiddenAt(clock)) {
      _loading = false;
      return;
    }
    _lastLoad[widget.placement] = clock;
    _loadNative();
  }

  void _loadNative() {
    final colors = Theme.of(context).colorScheme;
    _look = _lookOf(context);
    unawaited(
      NativeAd(
        adUnitId: nativeUnit(widget.placement),
        factoryId: 'peercatCard',
        request: const AdRequest(),
        nativeAdOptions: NativeAdOptions(
          adChoicesPlacement: AdChoicesPlacement.topRightCorner,
          // A video plays only while the card is in view, never aloud.
          videoOptions: VideoOptions(startMuted: true),
        ),
        customOptions: {
          'badge': AdLocalizations.of(context).adBadge,
          'surface': colors.surface.toARGB32(),
          'line': colors.outlineVariant.toARGB32(),
          'ink': colors.onSurface.toARGB32(),
          'ink2': colors.onSurfaceVariant.toARGB32(),
          'sunk': colors.surfaceContainerHigh.toARGB32(),
        },
        listener: NativeAdListener(
          onAdLoaded: (ad) => _show(ad as NativeAd),
          onAdFailedToLoad: (ad, _) {
            unawaited(ad.dispose());
            _loadBanner();
          },
        ),
      ).load(),
    );
  }

  void _loadBanner() {
    if (!mounted || !_active) {
      _loading = false;
      return;
    }
    final width = context.size?.width ?? MediaQuery.sizeOf(context).width;
    unawaited(
      BannerAd(
        adUnitId: bannerUnit,
        size: AdSize.getInlineAdaptiveBannerAdSize(
          width.truncate(),
          _bannerMaxHeight,
        ),
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) async {
            final size = await (ad as BannerAd).getPlatformAdSize();
            if (size == null) {
              _loading = false;
              unawaited(ad.dispose());
              return;
            }
            _bannerSize = Size(size.width.toDouble(), size.height.toDouble());
            _show(ad);
          },
          onAdFailedToLoad: (ad, _) {
            _loading = false;
            unawaited(ad.dispose());
          },
        ),
      ).load(),
    );
  }

  void _show(AdWithView ad) {
    _loading = false;
    if (!mounted || !_active) {
      unawaited(ad.dispose());
      return;
    }
    final last = _lastPointer;
    final still = last == null ? _quiet : DateTime.now().difference(last);
    if (still < _quiet) {
      _quietTimer = Timer(_quiet - still, () => _show(ad));
      return;
    }
    setState(() {
      _drop();
      _ad = ad;
    });
    if (ad is NativeAd) _schedule();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(adControllerProvider.select((state) => state.hiddenUntil), (
      _,
      _,
    ) {
      setState(_drop);
      _schedule();
    });
    final ad = _ad;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: ad == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  if (ad is NativeAd)
                    SizedBox(
                      height: _cardHeight * scale.clamp(1, 1.6),
                      child: AdWidget(key: ObjectKey(ad), ad: ad),
                    )
                  else ...[
                    Text(
                      AdLocalizations.of(context).adBadge,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Center(
                      child: SizedBox.fromSize(
                        size: _bannerSize,
                        child: AdWidget(key: ObjectKey(ad), ad: ad),
                      ),
                    ),
                  ],
                  if (widget.placement == .dashboard)
                    TextButton.icon(
                      onPressed: () => unawaited(hideForADay(context, ref)),
                      icon: const Icon(Symbols.play_circle_rounded),
                      label: Text(
                        AdLocalizations.of(context).adsHideFor24hLink,
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
