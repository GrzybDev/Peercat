import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/features/sessions/session.dart';

/// Builds its child again whenever the time it tells moves on, while its
/// route is shown: an age in whole seconds, then minutes and hours as a
/// duration is told, or a wait in whole seconds until it ends.
class Ticking extends ConsumerStatefulWidget {
  /// Ticks with the age of a moment.
  ///
  /// [since] the moment.
  /// [builder] builds the child from the time now.
  const new age({
    required DateTime this.since,
    required this.builder,
    super.key,
  }) : until = null;

  /// Ticks with the seconds left until a moment.
  ///
  /// [until] the moment.
  /// [builder] builds the child from the time now.
  const new countdown({
    required DateTime this.until,
    required this.builder,
    super.key,
  }) : since = null;

  /// The moment whose age the child tells.
  final DateTime? since;

  /// The moment the child counts down to.
  final DateTime? until;

  /// Builds the child from the time now.
  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  ConsumerState<Ticking> createState() => _TickingState();
}

class _TickingState extends ConsumerState<Ticking> {
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(Ticking oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedule();
  }

  // One wake-up each time the text changes, and none while hidden or after
  // a wait has ended.
  void _schedule() {
    _timer?.cancel();
    if (!TickerMode.valuesOf(context).enabled) return;
    final next = _untilChange(ref.read(clockProvider)());
    if (next == null) return;
    _timer = Timer(next, () {
      if (mounted) setState(_schedule);
    });
  }

  Duration? _untilChange(DateTime now) {
    if (widget.until case final until?) {
      final left = until.difference(now);
      return left.isNegative
          ? null
          : Duration(milliseconds: left.inMilliseconds % 1000 + 1);
    }
    final age = now.difference(widget.since!);
    final step = age < const Duration(minutes: 1)
        ? const Duration(seconds: 1)
        : age < const Duration(days: 1)
        ? const Duration(minutes: 1)
        : const Duration(hours: 1);
    return Duration(
      microseconds:
          step.inMicroseconds - age.inMicroseconds % step.inMicroseconds,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, ref.read(clockProvider)());
}
