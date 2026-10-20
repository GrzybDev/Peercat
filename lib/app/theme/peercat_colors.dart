import 'package:material_ui/material_ui.dart';

/// The colour tokens of the design, one set per theme.
///
/// Colour never carries meaning alone: states also have an icon and a shape,
/// servers a monogram.
final class const PeercatColors({
  /// The screen background, under cards.
  required final Color bg,

  /// Cards, sheets and lists.
  required final Color surface,

  /// Group headers and expanded rows.
  required final Color raise,

  /// Search fields and the tracks of bars.
  required final Color sunk,

  /// Switch tracks and rings.
  required final Color sunk2,

  /// The dimming under sheets and dialogs.
  required final Color scrim,

  /// Body text and numbers.
  required final Color ink,

  /// Icons and secondary text.
  required final Color ink2,

  /// Captions.
  required final Color muted,

  /// Hints in fields and arrows.
  required final Color faint,

  /// Dividers between rows.
  required final Color line,

  /// Outlines of buttons and tiles.
  required final Color line2,

  /// The brand colour for primary buttons and selection, also downloading.
  required final Color accent,

  /// Text and icons on [accent].
  required final Color onAccent,

  /// The background of selected tiles.
  required final Color accentSoft,

  /// Links and selected labels.
  required final Color accentText,

  /// Download lines and bars.
  required final Color down,

  /// The background of the downloading state.
  required final Color downSoft,

  /// Upload lines and bars.
  required final Color up,

  /// The background of the seeding state.
  required final Color upSoft,

  /// The seeding label and upload limits.
  required final Color upText,

  /// Arrows on [down] and [up] discs.
  required final Color onDirection,

  /// Finished items and connected servers.
  required final Color good,

  /// The background of the finished state.
  required final Color goodSoft,

  /// Labels such as "available".
  required final Color goodText,

  /// Bars of items that wait.
  required final Color attn,

  /// Captchas and counts of what needs attention.
  required final Color attnFill,

  /// The background of attention banners and timers.
  required final Color attnSoft,

  /// Text on [attnSoft].
  required final Color attnText,

  /// Text on [attnFill].
  required final Color onAttn,

  /// Errors and the button that deletes data.
  required final Color bad,

  /// The background of error banners.
  required final Color badSoft,

  /// Error descriptions.
  required final Color badText,

  /// Text and icons on [bad].
  required final Color onBad,

  /// The teal identity of a server.
  required final Color srvTeal,

  /// The violet identity of a server.
  required final Color srvViolet,

  /// The raspberry identity of a server.
  required final Color srvRaspberry,

  /// The slate identity of a server.
  required final Color srvSlate,

  /// The cocoa identity of a server.
  required final Color srvCocoa,

  /// The letter of a monogram on a server colour.
  required final Color onServer,

  /// Grid lines of charts.
  required final Color chartGrid,

  /// The shadow of raised cards.
  required final List<BoxShadow> cardShadow,

  /// The shadow of sheets, dialogs and menus.
  required final List<BoxShadow> overlayShadow,
}) extends ThemeExtension<PeercatColors> {
  /// Creates the tokens.
  this;

  /// The opacity of disabled controls.
  static const disabledOpacity = 0.45;

  /// The window's close button under the pointer, as Windows draws it in
  /// both themes.
  static const closeHover = Color(0xFFC42B1C);

  /// The cross on [closeHover].
  static const onCloseHover = Color(0xFFFFFFFF);

  /// The tokens of the light theme.
  static const light = PeercatColors(
    bg: Color(0xFFEDF0F6),
    surface: Color(0xFFFFFFFF),
    raise: Color(0xFFF6F8FC),
    sunk: Color(0xFFE4E9F1),
    sunk2: Color(0xFFD7DDE8),
    scrim: Color.fromRGBO(10, 15, 28, 0.46),
    ink: Color(0xFF0E1528),
    ink2: Color(0xFF36425A),
    muted: Color(0xFF5D6880),
    faint: Color(0xFF8790A5),
    line: Color(0xFFDDE2EB),
    line2: Color(0xFFC5CCDA),
    accent: Color(0xFF2B4EE6),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFE2E8FF),
    accentText: Color(0xFF2340C6),
    down: Color(0xFF2B4EE6),
    downSoft: Color(0xFFE2E8FF),
    up: Color(0xFFEE6A1F),
    upSoft: Color(0xFFFDE9DC),
    upText: Color(0xFFA9420A),
    onDirection: Color(0xFFFFFFFF),
    good: Color(0xFF178A4F),
    goodSoft: Color(0xFFDCF3E5),
    goodText: Color(0xFF0F683A),
    attn: Color(0xFFD99000),
    attnFill: Color(0xFFFFB51F),
    attnSoft: Color(0xFFFFF0C7),
    attnText: Color(0xFF6E4300),
    onAttn: Color(0xFF1D1400),
    bad: Color(0xFFD2382B),
    badSoft: Color(0xFFFDE5E2),
    badText: Color(0xFFA02217),
    onBad: Color(0xFFFFFFFF),
    srvTeal: Color(0xFF0F9E96),
    srvViolet: Color(0xFF7A55E8),
    srvRaspberry: Color(0xFFC0306E),
    srvSlate: Color(0xFF4B5568),
    srvCocoa: Color(0xFF8A5A44),
    onServer: Color(0xFFFFFFFF),
    chartGrid: Color.fromRGBO(14, 21, 40, 0.09),
    cardShadow: [
      BoxShadow(
        color: Color.fromRGBO(14, 21, 40, 0.06),
        offset: Offset(0, 1),
        blurRadius: 2,
      ),
      BoxShadow(
        color: Color.fromRGBO(14, 21, 40, 0.24),
        offset: Offset(0, 10),
        blurRadius: 26,
        spreadRadius: -14,
      ),
    ],
    overlayShadow: [
      BoxShadow(
        color: Color.fromRGBO(10, 15, 28, 0.42),
        offset: Offset(0, 18),
        blurRadius: 50,
        spreadRadius: -18,
      ),
      BoxShadow(
        color: Color.fromRGBO(10, 15, 28, 0.08),
        offset: Offset(0, 2),
        blurRadius: 6,
      ),
    ],
  );

  /// The tokens of the dark theme.
  static const dark = PeercatColors(
    bg: Color(0xFF090E1A),
    surface: Color(0xFF121A2C),
    raise: Color(0xFF18213A),
    sunk: Color(0xFF0D1424),
    sunk2: Color(0xFF1F2A44),
    scrim: Color.fromRGBO(0, 0, 0, 0.6),
    ink: Color(0xFFEAF0FB),
    ink2: Color(0xFFBAC4D8),
    muted: Color(0xFF8D98B0),
    faint: Color(0xFF66718A),
    line: Color(0xFF222D47),
    line2: Color(0xFF34415F),
    accent: Color(0xFF7690FF),
    onAccent: Color(0xFF08102A),
    accentSoft: Color(0xFF1B2756),
    accentText: Color(0xFFA9B8FF),
    down: Color(0xFF6584FF),
    downSoft: Color(0xFF1B2756),
    up: Color(0xFFE2681F),
    upSoft: Color(0xFF3A2215),
    upText: Color(0xFFFFB27E),
    onDirection: Color(0xFF0B1020),
    good: Color(0xFF4CD08D),
    goodSoft: Color(0xFF10301F),
    goodText: Color(0xFF9BEBC0),
    attn: Color(0xFFFFBE3D),
    attnFill: Color(0xFFFFBE3D),
    attnSoft: Color(0xFF362A0D),
    attnText: Color(0xFFFFD98A),
    onAttn: Color(0xFF1D1400),
    bad: Color(0xFFFF7A6B),
    badSoft: Color(0xFF3A1717),
    badText: Color(0xFFFFB4AA),
    onBad: Color(0xFF2A0905),
    srvTeal: Color(0xFF14A39A),
    srvViolet: Color(0xFF8B6CF0),
    srvRaspberry: Color(0xFFE5609F),
    srvSlate: Color(0xFF8A94A8),
    srvCocoa: Color(0xFFC08A6E),
    onServer: Color(0xFF08101F),
    chartGrid: Color.fromRGBO(234, 240, 251, 0.08),
    // Flutter has no inset shadows, so the faint inner highlight of the
    // design's dark cards is left out.
    cardShadow: [
      BoxShadow(
        color: Color.fromRGBO(0, 0, 0, 0.7),
        offset: Offset(0, 10),
        blurRadius: 26,
        spreadRadius: -14,
      ),
    ],
    overlayShadow: [
      BoxShadow(
        color: Color.fromRGBO(0, 0, 0, 0.8),
        offset: Offset(0, 18),
        blurRadius: 50,
        spreadRadius: -18,
      ),
      BoxShadow(color: Color.fromRGBO(255, 255, 255, 0.05), spreadRadius: 1),
    ],
  );

  /// The dark tokens with black surfaces, for OLED screens, where unlit
  /// pixels save power; cards stay apart by their outlines.
  static final PeercatColors pureBlack = dark._withSurfaces(
    bg: const Color(0xFF000000),
    surface: const Color(0xFF080B12),
    raise: const Color(0xFF0E131E),
    sunk: const Color(0xFF05070C),
  );

  /// The tokens of the theme around [context].
  ///
  /// [context] a context under the app's theme.
  static PeercatColors of(BuildContext context) =>
      Theme.of(context).extension<PeercatColors>()!;

  PeercatColors _withSurfaces({
    required Color bg,
    required Color surface,
    required Color raise,
    required Color sunk,
  }) => PeercatColors(
    bg: bg,
    surface: surface,
    raise: raise,
    sunk: sunk,
    sunk2: sunk2,
    scrim: scrim,
    ink: ink,
    ink2: ink2,
    muted: muted,
    faint: faint,
    line: line,
    line2: line2,
    accent: accent,
    onAccent: onAccent,
    accentSoft: accentSoft,
    accentText: accentText,
    down: down,
    downSoft: downSoft,
    up: up,
    upSoft: upSoft,
    upText: upText,
    onDirection: onDirection,
    good: good,
    goodSoft: goodSoft,
    goodText: goodText,
    attn: attn,
    attnFill: attnFill,
    attnSoft: attnSoft,
    attnText: attnText,
    onAttn: onAttn,
    bad: bad,
    badSoft: badSoft,
    badText: badText,
    onBad: onBad,
    srvTeal: srvTeal,
    srvViolet: srvViolet,
    srvRaspberry: srvRaspberry,
    srvSlate: srvSlate,
    srvCocoa: srvCocoa,
    onServer: onServer,
    chartGrid: chartGrid,
    cardShadow: cardShadow,
    overlayShadow: overlayShadow,
  );

  @override
  PeercatColors copyWith() => this;

  @override
  PeercatColors lerp(PeercatColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return PeercatColors(
      bg: mix(bg, other.bg),
      surface: mix(surface, other.surface),
      raise: mix(raise, other.raise),
      sunk: mix(sunk, other.sunk),
      sunk2: mix(sunk2, other.sunk2),
      scrim: mix(scrim, other.scrim),
      ink: mix(ink, other.ink),
      ink2: mix(ink2, other.ink2),
      muted: mix(muted, other.muted),
      faint: mix(faint, other.faint),
      line: mix(line, other.line),
      line2: mix(line2, other.line2),
      accent: mix(accent, other.accent),
      onAccent: mix(onAccent, other.onAccent),
      accentSoft: mix(accentSoft, other.accentSoft),
      accentText: mix(accentText, other.accentText),
      down: mix(down, other.down),
      downSoft: mix(downSoft, other.downSoft),
      up: mix(up, other.up),
      upSoft: mix(upSoft, other.upSoft),
      upText: mix(upText, other.upText),
      onDirection: mix(onDirection, other.onDirection),
      good: mix(good, other.good),
      goodSoft: mix(goodSoft, other.goodSoft),
      goodText: mix(goodText, other.goodText),
      attn: mix(attn, other.attn),
      attnFill: mix(attnFill, other.attnFill),
      attnSoft: mix(attnSoft, other.attnSoft),
      attnText: mix(attnText, other.attnText),
      onAttn: mix(onAttn, other.onAttn),
      bad: mix(bad, other.bad),
      badSoft: mix(badSoft, other.badSoft),
      badText: mix(badText, other.badText),
      onBad: mix(onBad, other.onBad),
      srvTeal: mix(srvTeal, other.srvTeal),
      srvViolet: mix(srvViolet, other.srvViolet),
      srvRaspberry: mix(srvRaspberry, other.srvRaspberry),
      srvSlate: mix(srvSlate, other.srvSlate),
      srvCocoa: mix(srvCocoa, other.srvCocoa),
      onServer: mix(onServer, other.onServer),
      chartGrid: mix(chartGrid, other.chartGrid),
      cardShadow: BoxShadow.lerpList(cardShadow, other.cardShadow, t)!,
      overlayShadow: BoxShadow.lerpList(overlayShadow, other.overlayShadow, t)!,
    );
  }
}
