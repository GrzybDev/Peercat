import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat_ads/l10n/ad_localizations.dart';
import 'package:peercat_ads/src/ad_controller.dart';
import 'package:peercat_ads/src/ad_units.dart';

/// Lays out a settings section from its title and rows.
typedef AdSettingsLayout = Widget Function(String title, List<Widget> rows);

/// The settings section about ads: the day without ads after a rewarded ad,
/// and Google's privacy choices where the law asks for them.
class AdSettings extends ConsumerWidget {
  /// Creates the section.
  ///
  /// [layout] draws the section the way the app draws its own.
  const new({required this.layout, super.key});

  /// Draws the section the way the app draws its own.
  final AdSettingsLayout layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AdLocalizations.of(context);
    final state = ref.watch(adControllerProvider);
    final until = state.hiddenUntil;
    final now = ref.watch(adClockProvider)();
    return layout(strings.adsSection, [
      if (until != null && state.hiddenAt(now))
        ListTile(
          leading: const Icon(Symbols.timer_rounded),
          title: Text(
            strings.adsHiddenTitle(_day(now, until), _time(context, until)),
          ),
          subtitle: Text(strings.adsHiddenHint),
        )
      else
        ListTile(
          leading: const Icon(Symbols.play_circle_rounded),
          title: Text(strings.adsHideFor24h),
          subtitle: Text(strings.adsHideFor24hHint),
          trailing: const Icon(Symbols.chevron_right_rounded),
          onTap: () => unawaited(hideForADay(context, ref)),
        ),
      if (ref.watch(adPrivacyChoicesProvider).value ?? false)
        ListTile(
          leading: const Icon(Symbols.shield_person_rounded),
          title: Text(strings.adsPrivacy),
          subtitle: Text(strings.adsPrivacyHint),
          trailing: const Icon(Symbols.chevron_right_rounded),
          onTap: () => unawaited(
            ref.read(adControllerProvider.notifier).showPrivacyChoices(),
          ),
        ),
    ]);
  }
}

// Ads come back at the same time on the next day, so the time alone would
// read as today's.
String _day(DateTime now, DateTime until) =>
    now.year == until.year && now.month == until.month && now.day == until.day
    ? 'today'
    : 'tomorrow';

String _time(BuildContext context, DateTime moment) =>
    DateFormat.Hm(Localizations.localeOf(context).toLanguageTag())
        .format(moment);

/// Shows a rewarded ad on request and tells how it ended.
///
/// [context] the screen that asked, for the message.
/// [ref] reaches the ads.
Future<void> hideForADay(BuildContext context, WidgetRef ref) async {
  final strings = AdLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final outcome = await ref
      .read(adControllerProvider.notifier)
      .hideForADay(rewardedUnit);
  final until = ref.read(adControllerProvider).hiddenUntil;
  if (!context.mounted) return;
  final message = switch (outcome) {
    .earned when until != null => strings.adsHiddenUntil(
      _day(ref.read(adClockProvider)(), until),
      _time(context, until),
    ),
    .unavailable => strings.adsRewardUnavailable,
    _ => null,
  };
  if (message != null) {
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}
