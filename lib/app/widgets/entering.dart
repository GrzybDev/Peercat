import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';

/// A list row that fades and rises into place when it first builds; the
/// first rows of a list enter one after another.
class Entering extends StatelessWidget {
  /// Creates the row.
  ///
  /// [child] the row.
  /// [index] the row's place, which delays the first rows in turn.
  const new({required this.child, this.index = 0, super.key});

  /// The row.
  final Widget child;

  /// The row's place, which delays the first rows in turn.
  final int index;

  @override
  Widget build(BuildContext context) {
    final delay = Motion.rowStagger * index.clamp(0, Motion.rowStaggerLimit);
    final total = Motion.rowIn + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motion(context, total),
      curve: Interval(
        delay.inMilliseconds / total.inMilliseconds,
        1,
        curve: Easing.standardDecelerate,
      ),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * Motion.rowInOffset),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
