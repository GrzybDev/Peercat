import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/profile_codec.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The keys Peercat stores its preferences under.
abstract final class PreferenceKeys {
  /// The app settings as JSON.
  static const settings = 'settings';

  /// The server profiles as a JSON list, in the user's order.
  static const servers = 'servers';

  /// When the user last looked at the app, in milliseconds since the epoch.
  static const lastVisit = 'lastVisit';

  /// The folders last used per server as JSON.
  static const folders = 'folders';

  /// The latest searches, newest first.
  static const searches = 'searches';

  /// What each server's items were when Peercat last looked, as JSON, for
  /// what changed while it did not watch.
  static const seen = 'seen';

  /// Every key, for the preferences cache.
  static const Set<String> all = {
    settings,
    servers,
    lastVisit,
    folders,
    searches,
    seen,
  };
}

/// Loads Peercat's preferences, before the first frame needs them.
Future<SharedPreferencesWithCache> loadPreferences() =>
    SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(
        allowList: PreferenceKeys.all,
      ),
    );

/// The preferences loaded at launch.
final preferencesProvider = Provider<SharedPreferencesWithCache>(
  (ref) => throw UnimplementedError('Overridden at launch'),
);

/// The app settings.
final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

/// Reads and changes the app settings.
class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final stored = ref
        .watch(preferencesProvider)
        .getString(PreferenceKeys.settings);
    if (stored == null) return const AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(stored) as Map<String, Object?>);
    } on FormatException {
      return const AppSettings();
    }
  }

  /// Changes the settings and stores them.
  ///
  /// [change] returns the new settings from the current ones.
  void update(AppSettings Function(AppSettings settings) change) {
    state = change(state);
    unawaited(
      ref
          .read(preferencesProvider)
          .setString(PreferenceKeys.settings, jsonEncode(state.toJson())),
    );
  }
}

/// The server profiles in the user's order.
final profilesProvider =
    NotifierProvider<ProfilesNotifier, List<ServerProfile>>(
      ProfilesNotifier.new,
    );

/// Reads, adds, changes and orders the server profiles.
class ProfilesNotifier extends Notifier<List<ServerProfile>> {
  @override
  List<ServerProfile> build() {
    final stored = ref
        .watch(preferencesProvider)
        .getString(PreferenceKeys.servers);
    if (stored == null) return const [];
    try {
      return [
        for (final json in jsonDecode(stored) as List<Object?>)
          if (json is Map<String, Object?>) ?profileFromJson(json),
      ];
    } on FormatException {
      return const [];
    }
  }

  /// Adds a profile, or replaces the one with the same id.
  ///
  /// [profile] the profile.
  void save(ServerProfile profile) {
    final index = state.indexWhere((known) => known.id == profile.id);
    _store([
      for (final (position, known) in state.indexed)
        if (position == index) profile else known,
      if (index < 0) profile,
    ]);
  }

  /// Removes a profile; its secrets are removed separately.
  ///
  /// [id] the profile's id.
  void remove(String id) => _store([
    for (final profile in state)
      if (profile.id != id) profile,
  ]);

  /// Moves a profile to another place in the order.
  ///
  /// [from] the profile's current position.
  /// [to] its new position.
  void move(int from, int to) {
    final profiles = [...state];
    profiles.insert(to, profiles.removeAt(from));
    _store(profiles);
  }

  void _store(List<ServerProfile> profiles) {
    state = profiles;
    unawaited(
      ref
          .read(preferencesProvider)
          .setString(
            PreferenceKeys.servers,
            jsonEncode([
              for (final profile in profiles) profileToJson(profile),
            ]),
          ),
    );
  }
}

/// When the user last looked at Peercat before this session, for the items
/// finished since then.
final lastVisitProvider = NotifierProvider<LastVisitNotifier, DateTime?>(
  LastVisitNotifier.new,
);

/// Remembers when the user last looked at Peercat.
///
/// The moment is stored when Peercat goes out of sight, so the next visit
/// shows what finished in between; the shown moment stays put meanwhile.
class LastVisitNotifier extends Notifier<DateTime?> {
  @override
  DateTime? build() {
    final visibility = ref.watch(appVisibilityProvider);
    void onVisibility() {
      if (!visibility.value) _store(DateTime.now());
    }

    visibility.addListener(onVisibility);
    ref.onDispose(() => visibility.removeListener(onVisibility));
    return switch (ref
        .read(preferencesProvider)
        .getInt(PreferenceKeys.lastVisit)) {
      final int milliseconds => DateTime.fromMillisecondsSinceEpoch(
        milliseconds,
      ),
      null => null,
    };
  }

  /// Hides what finished so far.
  ///
  /// [now] the current time.
  void clear(DateTime now) {
    state = now;
    _store(now);
  }

  void _store(DateTime moment) => unawaited(
    ref
        .read(preferencesProvider)
        .setInt(PreferenceKeys.lastVisit, moment.millisecondsSinceEpoch),
  );
}

/// The folders each server's added items went to, the last used first.
final folderHistoryProvider =
    NotifierProvider<FolderHistoryNotifier, Map<String, List<String>>>(
      FolderHistoryNotifier.new,
    );

/// Remembers the folders chosen when adding, per server.
class FolderHistoryNotifier extends Notifier<Map<String, List<String>>> {
  static const _kept = 8;

  @override
  Map<String, List<String>> build() {
    final stored = ref
        .watch(preferencesProvider)
        .getString(PreferenceKeys.folders);
    if (stored == null) return const {};
    try {
      return {
        for (final MapEntry(:key, :value)
            in (jsonDecode(stored) as Map<String, Object?>).entries)
          if (value is List<Object?>) key: [...value.whereType<String>()],
      };
    } on FormatException {
      return const {};
    }
  }

  /// Puts a folder first in a server's history.
  ///
  /// [serverId] the server profile's id.
  /// [folder] the folder.
  void remember(String serverId, String folder) {
    state = {
      ...state,
      serverId: [
        folder,
        ...?state[serverId]?.where((known) => known != folder),
      ].take(_kept).toList(),
    };
    unawaited(
      ref
          .read(preferencesProvider)
          .setString(PreferenceKeys.folders, jsonEncode(state)),
    );
  }
}
