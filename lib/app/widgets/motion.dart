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
