/// The places where the Google Play build of Peercat shows ads, empty in
/// every other build; a Play build replaces this package with one that has
/// the same names.
library;

import 'package:flutter/widgets.dart';

/// A screen with a place for an ad.
enum AdPlacement {
  /// The dashboard, under its speed and attention sections.
  dashboard,

  /// The end of the statistics.
  stats,

  /// The end of one server's statistics.
  serverStats,
}

/// The place for an ad on a screen, empty in this build.
class AdSlot extends StatelessWidget {
  /// Creates the place.
  ///
  /// [placement] the screen it is on.
  const new({required this.placement, super.key});

  /// The screen the place is on.
  final AdPlacement placement;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Lays out a settings section from its title and rows.
typedef AdSettingsLayout = Widget Function(String title, List<Widget> rows);

/// The settings section about ads, empty in this build.
class AdSettings extends StatelessWidget {
  /// Creates the section.
  ///
  /// [layout] draws the section the way the app draws its own.
  const new({required this.layout, super.key});

  /// Draws the section the way the app draws its own.
  final AdSettingsLayout layout;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// The texts of the ad widgets; none in this build.
const List<LocalizationsDelegate<Object?>> adLocalizationsDelegates = [];

/// The build that THIRD-PARTY-NOTICES.md names for components only this
/// build carries; this build has none.
const String? adNoticesBuild = null;
