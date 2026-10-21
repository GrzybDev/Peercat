import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/cat_logo.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/features/add/qr_scan.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/associations.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';
import 'package:peercat/platform/mobile/qr_scanner.dart';

/// What the dashboard shows before the first server: what Peercat is, the
/// ways to add a server and, on a desktop, becoming the default for magnet
/// links and torrent files.
class FirstRun extends ConsumerWidget {
  /// Creates the screen.
  ///
  /// [onTryDemo] adds the sample servers.
  const new({required this.onTryDemo, super.key});

  /// Adds the sample servers.
  final VoidCallback onTryDemo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final associations = ref.watch(associationsProvider);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: .min,
            children: [
              const ServerConstellation(),
              const SizedBox(height: 20),
              Text(
                strings.firstRunTitle,
                textAlign: .center,
                style: text.headlineSmall!.copyWith(fontSize: 24),
              ),
              const SizedBox(height: 12),
              Text(
                strings.firstRunBody,
                textAlign: .center,
                style: text.bodyLarge!.copyWith(
                  color: colors.ink2,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => context.go('/servers/new'),
                  icon: const Icon(Symbols.add_rounded),
                  label: Text(strings.addServer),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                spacing: 10,
                children: [
                  if (ref.watch(qrScannerProvider) != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => unawaited(scanToAdd(context, ref)),
                        icon: const Icon(Symbols.qr_code_scanner_rounded),
                        label: Text(strings.qrScanShort),
                      ),
                    ),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => context.go('/servers/search'),
                      icon: const Icon(Symbols.wifi_find_rounded),
                      label: Text(strings.lanSearch),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextButton(onPressed: onTryDemo, child: Text(strings.tryDemo)),
              if (associations != null) _DefaultOffer(associations),
            ],
          ),
        ),
      ),
    );
  }
}

/// Offers to open magnet links and torrent files with Peercat, until it
/// does.
class _DefaultOffer extends StatefulWidget {
  const new(this.associations);

  final Associations associations;

  @override
  State<_DefaultOffer> createState() => _DefaultOfferState();
}

class _DefaultOfferState extends State<_DefaultOffer> {
  late Future<DefaultApp> _magnet = widget.associations.defaultFor('magnet');

  Future<void> _makeDefault() async {
    await widget.associations.makeDefault([
      ...IntakeKind.magnet.targets,
      ...IntakeKind.torrent.targets,
    ]);
    if (mounted) {
      setState(() {
        _magnet = widget.associations.defaultFor('magnet');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return FutureBuilder(
      future: _magnet,
      builder: (context, snapshot) => MotionSize(
        duration: Motion.toggle,
        child: snapshot.data?.peercat ?? true
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(top: 20),
                child: Row(
                  spacing: 12,
                  children: [
                    Icon(Symbols.link_rounded, color: colors.ink2),
                    Expanded(
                      child: Text(
                        defaultTargetPlatform == .linux
                            ? strings.firstRunDefaultAppLinux
                            : strings.firstRunDefaultApp,
                        style: text.bodySmall!.copyWith(color: colors.ink2),
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () => unawaited(_makeDefault()),
                      child: Text(strings.associationsSetDefault),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// The cat with dashed links to the servers it could watch; it plays its
/// greeting once and then rests.
class ServerConstellation extends StatefulWidget {
  /// Creates the picture.
  ///
  /// [nodeIcon] the icon in the nodes, a plus by default.
  const new({this.nodeIcon = Symbols.add_rounded, super.key});

  /// The icon in the nodes.
  final IconData nodeIcon;

  @override
  State<ServerConstellation> createState() => _ServerConstellationState();
}

class _ServerConstellationState extends State<ServerConstellation>
    with SingleTickerProviderStateMixin {
  static const _size = 200.0;
  static const _cat = 92.0;

  // Top, bottom left and bottom right.
  static const List<double> _angles = [-pi / 2, pi * 0.83, pi * 0.17];

  // The links draw out once the head has popped in.
  late final AnimationController _links = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
    value: 1,
  );
  static const _linksStart = Interval(0.4, 1);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!reducedMotion(context)) _links.forward(from: 0);
  }

  @override
  void dispose() {
    _links.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    const radius = _size / 2 - 14;
    return SizedBox.square(
      dimension: _size,
      child: AnimatedBuilder(
        animation: _links,
        builder: (context, child) {
          final linear = _linksStart.transform(_links.value);
          final t = Curves.easeOutCubic.transform(linear);
          return Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size.square(_size),
                painter: _LinksPainter(
                  angles: _angles,
                  inner: _cat / 2 + 6,
                  outer: radius,
                  progress: t,
                  color: colors.line2,
                ),
              ),
              for (final angle in _angles)
                Transform.translate(
                  offset: Offset(cos(angle), sin(angle)) * radius,
                  child: Transform.scale(
                    scale: Curves.easeOutBack.transform(
                      ((linear - 0.5) * 2).clamp(0, 1),
                    ),
                    child: _Node(icon: widget.nodeIcon),
                  ),
                ),
              child!,
            ],
          );
        },
        child: const CatLogo(size: _cat, animate: true),
      ),
    );
  }
}

class _Node extends StatelessWidget {
  const new({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: colors.accent,
        shape: BoxShape.circle,
        border: Border.all(color: colors.bg, width: 3),
      ),
      child: Icon(icon, size: 16, color: colors.onAccent, weight: 700),
    );
  }
}

class _LinksPainter extends CustomPainter {
  const new({
    required this.angles,
    required this.inner,
    required this.outer,
    required this.progress,
    required this.color,
  });

  final List<double> angles;
  final double inner;
  final double outer;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (final angle in angles) {
      final direction = Offset(cos(angle), sin(angle));
      final end = inner + (outer - inner) * progress;
      for (var distance = inner; distance < end - 2; distance += 11) {
        canvas.drawLine(
          center + direction * distance,
          center + direction * min(distance + 5, end),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_LinksPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
