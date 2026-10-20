import 'package:material_ui/material_ui.dart';

/// Whether the system asks for reduced motion.
///
/// [context] a context under the app's media query.
bool reducedMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context);

/// Returns [duration], or zero when the system asks for reduced motion.
///
/// [context] a context under the app's media query.
/// [duration] the duration of the full motion.
Duration motion(BuildContext context, Duration duration) =>
    reducedMotion(context) ? Duration.zero : duration;

/// Animates the size of its child, or follows a change at once when the
/// system asks for reduced motion.
class MotionSize extends StatelessWidget {
  /// Creates the animation.
  ///
  /// [duration] the duration of the full motion.
  /// [child] the child whose size changes.
  /// [alignment] where the child sits while its size changes.
  const new({
    required this.duration,
    required this.child,
    this.alignment = Alignment.center,
    super.key,
  });

  /// The duration of the full motion.
  final Duration duration;

  /// The child whose size changes.
  final Widget child;

  /// Where the child sits while its size changes.
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final reduced = motion(context, duration);
    // With a zero duration AnimatedSize ends its animation inside its own
    // layout, which Flutter's layout checks reject.
    if (reduced == Duration.zero) return child;
    return AnimatedSize(duration: reduced, alignment: alignment, child: child);
  }
}
