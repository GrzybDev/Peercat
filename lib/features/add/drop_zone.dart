import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart'
    show DropRegion, DropRegionDropDetails;
import 'package:path/path.dart' as p;
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/add/add_input.dart';
import 'package:peercat/features/add/add_review.dart';
import 'package:peercat/features/add/intake_listener.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Files and links dragged over the window show the servers as drop
/// targets; what is dropped on one goes to its review, elsewhere to the
/// chooser.
class DropZone extends ConsumerStatefulWidget {
  /// Creates the zone.
  ///
  /// [child] the app below.
  const new({required this.child, super.key});

  /// The app below.
  final Widget child;

  @override
  ConsumerState<DropZone> createState() => _DropZoneState();
}

class _DropZoneState extends ConsumerState<DropZone> {
  final _tiles = <String, GlobalKey>{};
  var _dragging = false;
  String? _hovered;

  String? _serverAt(Offset position) {
    for (final MapEntry(:key, :value) in _tiles.entries) {
      final box = value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final origin = box.localToGlobal(Offset.zero);
      if ((origin & box.size).contains(position)) return key;
    }
    return null;
  }

  Offset _global(Offset local) =>
      (context.findRenderObject()! as RenderBox).localToGlobal(local);

  Future<void> _drop(DropRegionDropDetails details) async {
    final server = _serverAt(_global(details.localPosition));
    setState(() {
      _dragging = false;
      _hovered = null;
    });
    final files = <PickedFile>[];
    for (final path in details.filePaths) {
      try {
        files.add(
          PickedFile(
            name: p.basename(path),
            bytes: await File(path).readAsBytes(),
          ),
        );
      } on FileSystemException {
        // A dropped folder holds nothing to add by itself.
      }
    }
    final groups = [...parseFiles(files), ...parseText(details.text ?? '')];
    if (mounted) await openIntake(ref, groups, server: server);
  }

  @override
  Widget build(BuildContext context) => DropRegion(
    onDragEntered: (_) => setState(() => _dragging = true),
    onDragExited: () => setState(() {
      _dragging = false;
      _hovered = null;
    }),
    onDragUpdated: (position) {
      final hovered = _serverAt(_global(position));
      if (hovered != _hovered) setState(() => _hovered = hovered);
    },
    onDropped: (details) => unawaited(_drop(details)),
    child: Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedSwitcher(
              duration: motion(context, Motion.dropIn),
              child: _dragging
                  // It sits above the navigator, where no page gives text
                  // its style.
                  ? Material(
                      type: .transparency,
                      child: _Overlay(tiles: _tiles, hovered: _hovered),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Overlay extends ConsumerWidget {
  const new({required this.tiles, required this.hovered});

  final Map<String, GlobalKey> tiles;
  final String? hovered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final profiles = ref.watch(profilesProvider);
    return ColoredBox(
      color: colors.bg.withValues(alpha: 0.72),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: CustomPaint(
              foregroundPainter: _DashedBorder(color: colors.accent),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                    colors.accentSoft.withValues(alpha: 0.8),
                    colors.surface,
                  ),
                  borderRadius: BorderRadius.circular(Radii.sheet),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(30, 26, 30, 28),
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .stretch,
                    spacing: 18,
                    children: [
                      Row(
                        spacing: 14,
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.accent,
                              borderRadius: BorderRadius.circular(Radii.tile),
                            ),
                            child: SizedBox.square(
                              dimension: 52,
                              child: Icon(
                                Symbols.download_rounded,
                                color: colors.onAccent,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: .start,
                              children: [
                                Text(
                                  strings.dropTitle,
                                  style: text.headlineSmall,
                                ),
                                Text(
                                  strings.dropSubtitle,
                                  style: text.bodyMedium!.copyWith(
                                    color: colors.ink2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (profiles.isNotEmpty)
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final perRow = profiles.length.clamp(1, 3);
                            final width =
                                (constraints.maxWidth - 14 * (perRow - 1)) /
                                perRow;
                            return Wrap(
                              spacing: 14,
                              runSpacing: 14,
                              children: [
                                for (final profile in profiles)
                                  SizedBox(
                                    key: tiles.putIfAbsent(
                                      profile.id,
                                      GlobalKey.new,
                                    ),
                                    width: width,
                                    child: _Target(
                                      profile: profile,
                                      hovered: profile.id == hovered,
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      Row(
                        spacing: 10,
                        crossAxisAlignment: .start,
                        children: [
                          Icon(
                            Symbols.info_rounded,
                            size: 18,
                            color: colors.muted,
                          ),
                          Expanded(
                            child: Text(
                              strings.dropNote,
                              style: text.bodySmall!.copyWith(
                                color: colors.ink2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Target extends ConsumerWidget {
  const new({required this.profile, required this.hovered});

  final ServerProfile profile;
  final bool hovered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return AnimatedContainer(
      duration: motion(context, Motion.dropHighlight),
      constraints: const BoxConstraints(minHeight: 150),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(Radii.group),
        border: Border.all(
          color: hovered ? colors.accent : colors.line,
          width: hovered ? 2.5 : 1.5,
        ),
        boxShadow: [
          if (hovered)
            BoxShadow(
              color: colors.accent.withValues(alpha: 0.18),
              spreadRadius: 5,
            ),
        ],
      ),
      child: Column(
        mainAxisAlignment: .center,
        spacing: 6,
        children: [
          Monogram(profile, size: 26),
          Text(profile.name, style: text.titleMedium),
          Text(
            [
              serverDetail(context, ref, profile),
              if (hovered) strings.dropToReview,
            ].join('\n'),
            textAlign: .center,
            style: text.bodySmall!.copyWith(color: colors.muted),
          ),
        ],
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  const new({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(Radii.sheet),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = 2.5;
    for (final metric in path.computeMetrics()) {
      for (var start = 0.0; start < metric.length; start += 14) {
        canvas.drawPath(metric.extractPath(start, start + 8), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}
