import 'package:flutter/foundation.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart' show DragToMoveArea;
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/widgets/cat_logo.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/window_service.dart';

/// The window's own title bar, drawn in the app's colours: with the caption
/// buttons of Windows 11 on Windows and plain symbols on Linux.
class WindowTitleBar extends StatefulWidget {
  /// Creates the title bar.
  ///
  /// [window] the window it controls.
  const new({required this.window, super.key});

  /// The window it controls.
  final WindowService window;

  @override
  State<WindowTitleBar> createState() => _WindowTitleBarState();
}

class _WindowTitleBarState extends State<WindowTitleBar> {
  static const _height = 34.0;

  // Glyphs of the Segoe Fluent Icons font that Windows 11 draws its own
  // caption buttons with.
  static const _minimizeGlyph = '';
  static const _maximizeGlyph = '';
  static const _restoreGlyph = '';
  static const _closeGlyph = '';

  final GlobalKey _maximizeKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    // Windows 11 opens its snap layouts over the app's own maximise button.
    if (defaultTargetPlatform == .windows) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reportMaximize());
    }

    return Material(
      color: colors.surface,
      shape: Border(bottom: BorderSide(color: colors.line)),
      child: SizedBox(
        height: _height,
        child: Row(
          children: [
            Expanded(
              child: DragToMoveArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      const CatLogo(size: 18),
                      const SizedBox(width: 8),
                      Text(
                        AppLocalizations.of(context).appTitle,
                        style: Theme.of(context).textTheme.bodySmall!
                            .copyWith(fontWeight: .w400, color: colors.ink2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _CaptionButton(
              glyph: _minimizeGlyph,
              icon: Symbols.remove_rounded,
              onTap: widget.window.minimize,
            ),
            ValueListenableBuilder(
              valueListenable: widget.window.maximized,
              builder: (context, maximized, _) => _CaptionButton(
                key: _maximizeKey,
                glyph: maximized ? _restoreGlyph : _maximizeGlyph,
                icon: maximized
                    ? Symbols.filter_none_rounded
                    : Symbols.crop_square_rounded,
                onTap: widget.window.toggleMaximized,
              ),
            ),
            _CaptionButton(
              glyph: _closeGlyph,
              icon: Symbols.close_rounded,
              onTap: widget.window.close,
              hoverColor: PeercatColors.closeHover,
              hoverForeground: PeercatColors.onCloseHover,
            ),
          ],
        ),
      ),
    );
  }

  void _reportMaximize() {
    final box = _maximizeKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return;
    widget.window.setMaximizeButtonBounds(
      box.localToGlobal(Offset.zero) & box.size,
    );
  }
}

class _CaptionButton extends StatefulWidget {
  const new({
    required this.glyph,
    required this.icon,
    required this.onTap,
    this.hoverColor,
    this.hoverForeground,
    super.key,
  });

  final String glyph;
  final IconData icon;
  final VoidCallback onTap;
  final Color? hoverColor;
  final Color? hoverForeground;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final background = _hovered
        ? widget.hoverColor ?? colors.ink.withValues(alpha: 0.08)
        : Colors.transparent;
    final foreground = _hovered && widget.hoverForeground != null
        ? widget.hoverForeground!
        : colors.ink2;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 46,
          color: background,
          alignment: Alignment.center,
          // Only Windows has the font of its own caption buttons.
          child: defaultTargetPlatform == .windows
              ? Text(
                  widget.glyph,
                  style: TextStyle(
                    fontFamily: 'Segoe Fluent Icons',
                    fontFamilyFallback: const ['Segoe MDL2 Assets'],
                    fontSize: 10,
                    color: foreground,
                  ),
                )
              : Icon(widget.icon, size: 18, color: foreground),
        ),
      ),
    );
  }
}
