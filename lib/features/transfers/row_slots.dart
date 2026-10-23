import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/transfers/transfers_model.dart';

/// Grows the slots of rows whose items just came into the list and folds
/// away those of started packages that left it once their move showed,
/// over [Motion.rowCollapse] or at once with reduced motion, for a list
/// whose rows have fixed heights.
mixin RowSlots<T extends ConsumerStatefulWidget>
    on ConsumerState<T>, TickerProvider {
  final _growing = <ItemId, AnimationController>{};
  final _folding = <ItemId, AnimationController>{};

  /// How much of its height the slot of an item's row has, from 0 to 1.
  ///
  /// [id] the row's item.
  double heightOf(ItemId id) => switch ((_folding[id], _growing[id])) {
    (final folding?, _) => 1 - Easing.standard.transform(folding.value),
    (_, final growing?) => Easing.standard.transform(growing.value),
    _ => 1,
  };

  /// The row of an item at its full height, cut at what its slot has while
  /// it grows or folds.
  ///
  /// [id] the row's item.
  /// [extent] the row's full height.
  /// [row] the row.
  Widget slotted(ItemId id, double extent, Widget row) => heightOf(id) < 1
      ? ClipRect(
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: extent,
            maxHeight: extent,
            child: row,
          ),
        )
      : row;

  /// Starts growing the slots of arriving rows and folding those of leaving
  /// ones; called in build.
  void followRows() {
    ref
      ..listen(arrivalsProvider, (_, arrived) {
        // The next poll of any server replaces the arrivals, also while a
        // slot grows, so each slot grows to its end.
        for (final id in arrived.difference(_growing.keys.toSet())) {
          _slot(_growing, id)
            ..addStatusListener((status) {
              if (status.isCompleted) _growing.remove(id)!.dispose();
            })
            ..forward();
        }
      })
      ..listen(startingProvider, (_, starting) {
        final leaving = {
          for (final MapEntry(:key, :value) in starting.entries)
            if (value.leaving) key,
        };
        for (final id in _folding.keys.toSet().difference(leaving)) {
          _folding.remove(id)!.dispose();
        }
        for (final id in leaving.difference(_folding.keys.toSet())) {
          _slot(_folding, id).forward();
        }
      });
  }

  AnimationController _slot(
    Map<ItemId, AnimationController> slots,
    ItemId id,
  ) => slots[id] = AnimationController(
    vsync: this,
    duration: motion(context, Motion.rowCollapse),
  )..addListener(() => setState(() {}));

  @override
  void dispose() {
    for (final controller in [..._growing.values, ..._folding.values]) {
      controller.dispose();
    }
    super.dispose();
  }
}
