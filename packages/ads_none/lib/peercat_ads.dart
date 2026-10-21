/// The places where the Google Play build of Peercat shows ads, empty in
/// every other build; a Play build replaces this package with one that has
/// the same names.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// A screen with a place for an ad.
enum AdPlacement {
  /// The end of the dashboard.
  dashboard,

  /// The end of the statistics.
  stats,
}

/// The place for an ad at the end of a screen, empty in this build.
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

/// The settings row that opens the choices about ad privacy, empty in this
/// build.
class AdPrivacyTile extends StatelessWidget {
  /// Creates the row.
  const new({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// The licences of the ad libraries, for the app's licence page; none in
/// this build.
Iterable<LicenseEntry> adLicenses() => const [];
