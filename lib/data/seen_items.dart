import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meta/meta.dart';
import 'package:peercat/data/preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What Peercat last saw of one server's items, by their ids on the server,
/// so it can tell what changed while it did not watch.
@immutable
final class const SeenItems({
  /// The items that were done.
  final Set<String> done = const {},

  /// The items stopped on an error.
  final Set<String> failed = const {},

  /// The other items.
  final Set<String> other = const {},
}) {
  /// Creates the record.
  this;

  /// Reads a record written by [toJson].
  ///
  /// [json] the stored values.
  factory fromJson(Map<String, Object?> json) {
    Set<String> ids(String key) => switch (json[key]) {
      final List<Object?> ids => {...ids.whereType<String>()},
      _ => const {},
    };
    return SeenItems(
      done: ids('done'),
      failed: ids('failed'),
      other: ids('other'),
    );
  }

  /// Every item seen.
  Set<String> get all => {...done, ...failed, ...other};

  /// Returns the values to store.
  Map<String, Object?> toJson() => {
    'done': [...done],
    'failed': [...failed],
    'other': [...other],
  };

  @override
  bool operator ==(Object other) =>
      other is SeenItems &&
      _same(other.done, done) &&
      _same(other.failed, failed) &&
      _same(other.other, this.other);

  @override
  int get hashCode => Object.hash(done.length, failed.length, other.length);

  static bool _same(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);
}

/// What Peercat last saw of each server, by profile id.
final seenItemsProvider = Provider<SeenItemsStore>(
  (ref) => SeenItemsStore(ref.watch(preferencesProvider)),
);

/// Keeps what Peercat last saw of each server in the preferences.
class SeenItemsStore {
  /// Creates the store.
  ///
  /// [_preferences] the preferences loaded at launch.
  new(this._preferences);

  final SharedPreferencesWithCache _preferences;

  /// What was seen of each server, by profile id; empty before the first
  /// time.
  Map<String, SeenItems> read() {
    final stored = _preferences.getString(PreferenceKeys.seen);
    if (stored == null) return const {};
    try {
      return {
        for (final MapEntry(:key, :value)
            in (jsonDecode(stored) as Map<String, Object?>).entries)
          if (value is Map<String, Object?>) key: SeenItems.fromJson(value),
      };
    } on FormatException {
      return const {};
    }
  }

  /// Stores what was seen of each server.
  ///
  /// [seen] the records by profile id.
  Future<void> write(Map<String, SeenItems> seen) => _preferences.setString(
    PreferenceKeys.seen,
    jsonEncode({
      for (final MapEntry(:key, :value) in seen.entries) key: value.toJson(),
    }),
  );
}
