import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat_ads/l10n/ad_localizations.dart';
import 'package:peercat_ads/src/ad_controller.dart';

/// Lays out a settings section from its title and rows.
typedef AdSettingsLayout = Widget Function(String title, List<Widget> rows);

/// The settings section about ads: Google's privacy choices where the law
/// asks for them.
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
    if (!(ref.watch(adPrivacyChoicesProvider).value ?? false)) {
      return const SizedBox.shrink();
    }
    return layout(strings.adsSection, [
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
