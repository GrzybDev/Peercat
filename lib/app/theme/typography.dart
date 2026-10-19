import 'package:material_ui/material_ui.dart';

/// The type scale of the design, set in the bundled fonts.
///
/// Every style uses tabular figures, so numbers keep their width while they
/// update.
abstract final class PeercatTypography {
  /// The family of all text except code-like values.
  static const family = 'Archivo';

  /// The family of hashes, addresses, paths and shortcuts.
  static const monoFamily = 'IBM Plex Mono';

  static const _tabularFigures = [FontFeature.tabularFigures()];

  /// The text roles of the design:
  ///
  /// * display: live numbers ([TextTheme.displayLarge]) and the medium numbers
  ///   of cards and details;
  /// * [TextTheme.titleLarge] and the larger headlines: screen headings;
  /// * [TextTheme.headlineSmall]: titles of sheets and dialogs;
  /// * [TextTheme.titleMedium]: section headings;
  /// * [TextTheme.titleSmall]: names in list rows;
  /// * body: text and fields, [TextTheme.bodySmall] for captions;
  /// * [TextTheme.labelLarge]: buttons;
  /// * [TextTheme.labelMedium]: group overlines, shown in capitals;
  /// * [TextTheme.labelSmall]: table headers.
  static final textTheme = TextTheme(
    displayLarge: _style(50, 46, 720, width: 78, tracking: -0.015),
    displayMedium: _style(42, 42, 720, width: 80, tracking: -0.015),
    displaySmall: _style(32, 32, 720, width: 80, tracking: -0.015),
    headlineLarge: _screenHeading,
    headlineMedium: _screenHeading,
    headlineSmall: _style(20, 24, 720, width: 106),
    titleLarge: _screenHeading,
    titleMedium: _style(16.5, 20, 720, width: 106),
    titleSmall: _style(14.5, 19, 600),
    bodyLarge: _body,
    bodyMedium: _body,
    bodySmall: _style(12.5, 16, 500),
    labelLarge: _style(15, 15, 650),
    labelMedium: _style(12, 16, 680, tracking: 0.07),
    labelSmall: _style(12.5, 16, 650),
  );

  /// Hashes, addresses, paths and shortcuts.
  static const mono = TextStyle(
    fontFamily: monoFamily,
    fontSize: 12.5,
    height: 17 / 12.5,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
    fontFeatures: _tabularFigures,
  );

  static final TextStyle _screenHeading = _style(
    23,
    25,
    720,
    width: 108,
    tracking: -0.01,
  );

  static final TextStyle _body = _style(15, 20, 400);

  /// [tracking] is the letter spacing in ems, as the design gives it.
  static TextStyle _style(
    double size,
    double lineHeight,
    int weight, {
    double? width,
    double tracking = 0,
  }) => TextStyle(
    fontFamily: family,
    fontSize: size,
    height: lineHeight / size,
    fontWeight: FontWeight(weight),
    letterSpacing: tracking * size,
    fontFeatures: _tabularFigures,
    fontVariations: width == null ? null : [FontVariation.width(width)],
  );
}
