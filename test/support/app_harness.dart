import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/data/profile_codec.dart';
import 'package:peercat/data/secret_store.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/client_factory.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:peercat/platform/notifications/notification_service.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Secrets kept in memory, as no secure storage runs in tests.
final class MemorySecrets implements SecretBackend {
  /// The stored secrets by key.
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// The sample servers, as "Try it on sample data" adds them.
const demoProfiles = [
  ServerProfile(
    id: 'demo-nas',
    name: 'NAS',
    connection: DemoConnection(server: .nas),
  ),
  ServerProfile(
    id: 'demo-seedbox',
    name: 'Seedbox',
    connection: DemoConnection(server: .seedbox),
    color: .violet,
  ),
  ServerProfile(
    id: 'demo-computer',
    name: 'Computer',
    connection: DemoConnection(server: .computer),
    color: .raspberry,
  ),
];

/// Starts Peercat as a launch would, on preferences that hold [profiles]
/// and [settings], and returns its container.
///
/// [tester] the widget tester.
/// [profiles] the servers kept from earlier launches.
/// [settings] the settings kept from earlier launches.
/// [factory] creates the servers' clients, the real one by default.
/// [visible] whether Peercat is in front.
/// [overrides] more services replaced for the test.
Future<ProviderContainer> pumpPeercat(
  WidgetTester tester, {
  List<ServerProfile> profiles = const [],
  AppSettings settings = const AppSettings(),
  ClientFactory? factory,
  ValueNotifier<bool>? visible,
  List<Override> overrides = const [],
}) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData({
        PreferenceKeys.settings: jsonEncode(settings.toJson()),
        PreferenceKeys.servers: jsonEncode([
          for (final profile in profiles) profileToJson(profile),
        ]),
      });
  final preferences = await tester.runAsync(loadPreferences);
  // The scope owns the container, so unmounting the app at the end of the
  // test stops every session's timers.
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        preferencesProvider.overrideWithValue(preferences!),
        notificationServiceProvider.overrideWithValue(NotificationService()),
        secretStoreProvider.overrideWithValue(SecretStore(MemorySecrets())),
        appVisibilityProvider.overrideWithValue(visible ?? ValueNotifier(true)),
        if (factory != null) clientFactoryProvider.overrideWithValue(factory),
        ...overrides,
      ],
      retry: (_, _) => null,
      child: const PeercatApp(),
    ),
  );
  return ProviderScope.containerOf(tester.element(find.byType(PeercatApp)));
}
