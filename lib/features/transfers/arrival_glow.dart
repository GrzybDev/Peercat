import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/transfers/transfers_model.dart';

/// Lights a row up for a moment when its item has just come into the list,
/// as after a start of a package that waited in the link grabber, so that
/// the eye finds where it went; nothing moves with reduced motion.
class ArrivalGlow extends ConsumerStatefulWidget {
  /// Creates the glow.
  ///
  /// [id] the row's item.
  /// [child] the row.
  const new({required this.id, required this.child, super.key});

  /// The row's item.
  final ItemId id;

  /// The row.
  final Widget child;

  @override
  ConsumerState<ArrivalGlow> createState() => _ArrivalGlowState();
}

class _ArrivalGlowState extends ConsumerState<ArrivalGlow>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, value: 1);

  @override
  void initState() {
    super.initState();
    // A row built for an item of the latest poll, as the list makes it.
    if (ref.read(arrivalsProvider).contains(widget.id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _glow();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _glow() {
    final duration = motion(context, Motion.arrival);
    if (duration == Duration.zero) return;
    _controller
      ..duration = duration
      ..forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(arrivalsProvider.select((ids) => ids.contains(widget.id)), (
      was,
      now,
    ) {
      if (now && was != true) _glow();
    });
    final color = PeercatColors.of(context).accentSoft;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: color.withValues(
            alpha: color.a * Easing.standard.transform(1 - _controller.value),
          ),
        ),
        child: child,
      ),
      child: widget.child,
    );
  }
}
