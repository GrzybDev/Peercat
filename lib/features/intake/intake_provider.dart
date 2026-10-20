import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/domain/intake_item.dart';

/// Links and files received from the system, oldest first.
final intakeProvider = NotifierProvider<IntakeNotifier, List<IntakeItem>>(
  IntakeNotifier.new,
);

/// Collects links and files received from the system.
class IntakeNotifier extends Notifier<List<IntakeItem>> {
  @override
  List<IntakeItem> build() => const [];

  /// Adds received links and files.
  ///
  /// [items] the received links and files.
  void addAll(Iterable<IntakeItem> items) {
    if (items.isEmpty) return;
    state = [...state, ...items];
  }

  /// Hands out the received links and files and forgets them.
  List<IntakeItem> take() {
    final items = state;
    state = const [];
    return items;
  }
}
