import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderFamily;
import 'package:meta/meta.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/sessions/session.dart';

/// A list's items in their order.
@immutable
final class const Listing({
  /// The items in their order.
  required final List<ItemId> rows,

  /// How many items there are in the list's scope.
  required final int total,
}) {
  /// Creates the listing.
  this;

  @override
  bool operator ==(Object other) =>
      other is Listing &&
      other.total == total &&
      const ListEquality<ItemId>().equals(other.rows, rows);

  @override
  int get hashCode => Object.hash(total, rows.length);
}

/// The items of the list of one server, or of all servers for null.
final ProviderFamily<Listing, String?> listingProvider = Provider.family((
  ref,
  server,
) {
  final sessions = ref.watch(allSessionsProvider);
  final items = [
    for (final (profile, session) in sessions)
      if (server == null || profile.id == server) ...session.items.values,
  ];
  return Listing(
    rows: [for (final item in items) item.id],
    total: items.length,
  );
});
