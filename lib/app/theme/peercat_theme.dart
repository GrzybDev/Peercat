import 'package:flutter/foundation.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';

/// The app's light and dark themes, built from the design tokens.
///
/// Controls are touch-sized on phones and pointer-sized on desktops.
abstract final class PeercatTheme {
  /// The light theme.
  static ThemeData light() => _build(PeercatColors.light, .light);

  /// The dark theme.
  ///
  /// [pureBlack] whether surfaces are black, for OLED screens.
  static ThemeData dark({bool pureBlack = false}) =>
      _build(pureBlack ? PeercatColors.pureBlack : PeercatColors.dark, .dark);

  static ThemeData _build(PeercatColors c, Brightness brightness) {
    final scheme = _scheme(c, brightness);
    final icons = IconThemeData(
      color: c.ink2,
      size: 22,
      fill: 0,
      weight: 450,
      grade: 0,
      opticalSize: 24,
    );
    final base = ThemeData(
      colorScheme: scheme,
      fontFamily: PeercatTypography.family,
      textTheme: PeercatTypography.textTheme,
      iconTheme: icons,
      // Every size comes from the design, also on desktops, where Material
      // would otherwise shrink controls.
      visualDensity: .standard,
      scaffoldBackgroundColor: c.bg,
      extensions: [c],
    );
    final text = base.textTheme;
    final desktop = switch (defaultTargetPlatform) {
      .windows || .linux || .macOS => true,
      .android || .iOS || .fuchsia => false,
    };
    final button = desktop
        ? (
            height: Sizes.desktopButton,
            radius: Radii.desktopButton,
            padding: 12.0,
            label: text.labelLarge!.copyWith(fontSize: 13, fontWeight: .w600),
            icon: 18.0,
          )
        : (
            height: Sizes.button,
            radius: Radii.button,
            padding: 18.0,
            label: text.labelLarge!,
            icon: 20.0,
          );
    final buttonStyle = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size.square(button.height)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: button.padding),
      ),
      shape: WidgetStatePropertyAll(_rounded(button.radius)),
      textStyle: WidgetStatePropertyAll(button.label),
      iconSize: WidgetStatePropertyAll(button.icon),
    );
    final menuShape = _rounded(Radii.menu, side: BorderSide(color: c.line));
    final menuText = text.bodyMedium!.copyWith(fontSize: 13);

    return base.copyWith(
      // Back and close buttons that pages do not draw themselves take the
      // app's icon font too.
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) => const Icon(Symbols.arrow_back_rounded),
        closeButtonIconBuilder: (_) => const Icon(Symbols.close_rounded),
      ),
      appBarTheme: AppBarThemeData(
        backgroundColor: c.bg,
        foregroundColor: c.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 58,
        titleTextStyle: text.titleLarge,
        iconTheme: icons,
        actionsIconTheme: icons,
        actionsPadding: const EdgeInsetsDirectional.only(end: 6),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: .antiAlias,
        shape: _rounded(Radii.group, side: BorderSide(color: c.line)),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 12),
        minTileHeight: 56,
        minVerticalPadding: 10,
        horizontalTitleGap: 13,
        iconColor: c.ink2,
        selectedColor: c.accentText,
        selectedTileColor: c.accentSoft,
        titleTextStyle: text.bodyLarge!.copyWith(fontWeight: .w600),
        subtitleTextStyle: text.bodySmall!.copyWith(color: c.muted),
        leadingAndTrailingTextStyle: text.bodyMedium!.copyWith(
          fontSize: 13.5,
          color: c.muted,
        ),
      ),
      chipTheme: ChipThemeData(
        color: _byState(c.surface, selected: c.accentSoft),
        side: WidgetStateBorderSide.resolveWith(
          (states) => BorderSide(
            color: _byState(c.line2, selected: c.accent).resolve(states),
          ),
        ),
        shape: _rounded(Radii.chip),
        labelStyle: text.bodyMedium!.copyWith(
          fontSize: 14,
          height: 20 / 14,
          fontWeight: const FontWeight(550),
          color: _byState(c.ink2, selected: c.accentText),
        ),
        iconTheme: icons.copyWith(color: c.ink2, size: 18),
        padding: const EdgeInsets.all(9),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        showCheckmark: false,
        elevation: 0,
        pressElevation: 0,
      ),
      filledButtonTheme: FilledButtonThemeData(style: buttonStyle),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: buttonStyle.copyWith(
          foregroundColor: _byState(c.ink),
          backgroundColor: desktop ? _byState(c.surface) : null,
          side: WidgetStatePropertyAll(
            BorderSide(color: c.line2, width: desktop ? 1 : 1.5),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: buttonStyle.copyWith(
          foregroundColor: _byState(c.accentText),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 10),
          ),
        ),
      ),
      // The design has no raised buttons; ElevatedButton is its neutral
      // button.
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: buttonStyle.copyWith(
          backgroundColor: _byState(c.sunk),
          foregroundColor: _byState(c.ink),
          elevation: const WidgetStatePropertyAll(0),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(
            Size.square(desktop ? Sizes.desktopButton : Sizes.minTarget),
          ),
          iconSize: WidgetStatePropertyAll(desktop ? 18 : 22),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: _byState(c.faint, selected: c.onAccent),
        trackColor: _byState(c.sunk2, selected: c.accent),
        trackOutlineColor: _byState(c.line2, selected: c.accent),
        trackOutlineWidth: const WidgetStatePropertyAll(2),
        thumbIcon: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Icon(Symbols.check_rounded, color: c.accent, weight: 700)
              : null,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: _byState(c.surface, selected: c.accent),
        checkColor: WidgetStatePropertyAll(c.onAccent),
        side: BorderSide(color: c.line2, width: 2),
        // Flutter's box is 18 px, not the design's 24 px, so the corners
        // shrink with it.
        shape: _rounded(5),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 8,
        activeTrackColor: c.accent,
        inactiveTrackColor: c.sunk,
        thumbColor: c.accent,
        overlayColor: c.accent.withValues(alpha: 0.12),
        valueIndicatorColor: c.ink,
        valueIndicatorTextStyle: text.bodySmall!.copyWith(color: c.surface),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.down,
        linearTrackColor: c.sunk,
        linearMinHeight: 8,
        borderRadius: BorderRadius.circular(4),
        strokeWidth: 3,
        strokeCap: .round,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        modalBackgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: c.scrim,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(Radii.sheet),
          ),
        ),
        showDragHandle: true,
        dragHandleColor: c.line2,
        dragHandleSize: const Size(44, 5),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        barrierColor: c.scrim,
        shape: _rounded(Radii.dialog),
        titleTextStyle: text.headlineSmall,
        contentTextStyle: text.bodyMedium!.copyWith(
          fontSize: 14,
          height: 1.45,
          color: c.ink2,
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.ink,
        contentTextStyle: text.bodyMedium!.copyWith(
          fontSize: 14,
          height: 1.3,
          color: c.surface,
        ),
        actionTextColor: scheme.inversePrimary,
        closeIconColor: c.surface,
        behavior: .floating,
        shape: _rounded(Radii.button),
        insetPadding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      ),
      tooltipTheme: TooltipThemeData(
        // No overlay shadow: its negative spread is larger than a tooltip is
        // tall, which Flutter draws as a hard bar.
        decoration: BoxDecoration(
          color: c.ink,
          borderRadius: BorderRadius.circular(Radii.tooltip),
        ),
        textStyle: text.bodySmall!.copyWith(
          fontSize: 12,
          fontWeight: .w400,
          color: c.surface,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: c.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 14,
        ),
        hintStyle: text.bodyLarge!.copyWith(color: c.faint),
        labelStyle: text.bodyLarge!.copyWith(color: c.muted),
        floatingLabelStyle: text.bodyLarge!.copyWith(color: c.accentText),
        helperStyle: text.bodySmall!.copyWith(color: c.muted),
        errorStyle: text.bodySmall!.copyWith(color: c.badText),
        prefixIconColor: c.muted,
        suffixIconColor: c.muted,
        border: _field(c.line2),
        enabledBorder: _field(c.line2),
        focusedBorder: _field(c.accent),
        errorBorder: _field(c.bad),
        focusedErrorBorder: _field(c.bad),
        disabledBorder: _field(c.line),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: c.attnFill,
        textColor: c.onAttn,
        largeSize: 19,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        textStyle: text.labelSmall!.copyWith(
          fontSize: 11.5,
          fontWeight: const FontWeight(750),
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(c.surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(menuShape),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
        ),
      ),
      menuButtonTheme: MenuButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, Sizes.menuItem)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 10),
          ),
          shape: WidgetStatePropertyAll(_rounded(Radii.menuItem)),
          textStyle: WidgetStatePropertyAll(menuText),
          foregroundColor: _byState(c.ink),
          iconColor: _byState(c.ink2),
          iconSize: const WidgetStatePropertyAll(18),
          overlayColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.hovered) ||
                    states.contains(WidgetState.focused)
                ? c.accentSoft
                : null,
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: menuShape,
        textStyle: menuText.copyWith(color: c.ink),
      ),
    );
  }

  static ColorScheme _scheme(PeercatColors c, Brightness brightness) {
    final isLight = brightness == .light;
    return ColorScheme(
      brightness: brightness,
      primary: c.accent,
      onPrimary: c.onAccent,
      primaryContainer: c.accentSoft,
      onPrimaryContainer: c.accentText,
      secondary: c.ink2,
      onSecondary: c.surface,
      secondaryContainer: c.accentSoft,
      onSecondaryContainer: c.accentText,
      tertiary: c.up,
      onTertiary: c.onDirection,
      tertiaryContainer: c.upSoft,
      onTertiaryContainer: c.upText,
      error: c.bad,
      onError: c.onBad,
      errorContainer: c.badSoft,
      onErrorContainer: c.badText,
      surface: c.surface,
      onSurface: c.ink,
      onSurfaceVariant: c.ink2,
      surfaceDim: c.bg,
      surfaceBright: c.raise,
      // The containers follow what the design's surfaces are for: wells such
      // as search fields and switch tracks are the high ones, in both themes.
      surfaceContainerLowest: c.surface,
      surfaceContainerLow: c.raise,
      surfaceContainer: c.bg,
      surfaceContainerHigh: c.sunk,
      surfaceContainerHighest: c.sunk2,
      outline: c.line2,
      outlineVariant: c.line,
      // The design tints its light shadows with the ink colour.
      shadow: isLight ? c.ink : Colors.black,
      scrim: c.scrim,
      inverseSurface: c.ink,
      onInverseSurface: c.surface,
      inversePrimary: isLight ? c.accentSoft : c.accent,
      surfaceTint: Colors.transparent,
    );
  }

  /// A colour for every state of a control: [selected] when selected, both
  /// faded when disabled.
  static WidgetStateColor _byState(Color color, {Color? selected}) =>
      WidgetStateColor.resolveWith((states) {
        final base = states.contains(WidgetState.selected)
            ? selected ?? color
            : color;
        return states.contains(WidgetState.disabled)
            ? base.withValues(alpha: base.a * PeercatColors.disabledOpacity)
            : base;
      });

  static RoundedRectangleBorder _rounded(
    double radius, {
    BorderSide side = BorderSide.none,
  }) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(radius),
    side: side,
  );

  static OutlineInputBorder _field(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(Radii.field),
    borderSide: BorderSide(color: color, width: 1.5),
  );
}
