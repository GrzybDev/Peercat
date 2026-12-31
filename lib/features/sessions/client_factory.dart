import 'dart:io';

import 'package:flutter/services.dart' show appBuildName;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/clients/demo/demo_client.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_client.dart';
import 'package:peercat/clients/transmission/transmission_client.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/data/secret_store.dart';
import 'package:peercat/domain/server.dart';

/// How this build names itself to servers, with the version from
/// pubspec.yaml.
final String peercatIdentifier = clientIdentifier(
  version: appBuildName!,
  os: Platform.operatingSystem,
);

/// Connecting needs a password that is not kept.
final class PasswordNeeded implements Exception {
  /// Creates the reason.
  const new();
}

/// Connecting through My.JDownloader needs signing in again.
final class SignInNeeded implements Exception {
  /// Creates the reason.
  const new();
}

/// Creates the client of a server profile with the secrets it needs.
abstract interface class ClientFactory {
  /// Creates the client; throws [PasswordNeeded] or [SignInNeeded] when a
  /// secret is missing.
  ///
  /// [profile] the server profile.
  /// [password] the password typed for this session, if any.
  /// [onRoute] hears each route tried as the client connects, where a
  /// server has several.
  Future<DownloadClient> create(
    ServerProfile profile, {
    String? password,
    RouteListener? onRoute,
  });
}

/// Creates clients with the secrets kept in secure storage.
final class StoredSecretsClientFactory implements ClientFactory {
  /// Creates the factory.
  ///
  /// [_secrets] the kept secrets.
  /// [_profiles] reads every server profile.
  new(this._secrets, this._profiles);

  final SecretStore _secrets;
  final List<ServerProfile> Function() _profiles;

  @override
  Future<DownloadClient> create(
    ServerProfile profile, {
    String? password,
    RouteListener? onRoute,
  }) async {
    final id = profile.id;
    switch (profile.connection) {
      case final TransmissionConnection connection:
        final kept = profile.askForPassword
            ? null
            : await _secrets.password(id);
        final secret = password ?? kept;
        if (secret == null &&
            connection.username != null &&
            profile.askForPassword) {
          throw const PasswordNeeded();
        }
        return TransmissionClient(
          serverId: id,
          connection: connection,
          password: secret,
          onRoute: onRoute,
        );
      case final MyJDownloaderConnection connection:
        final secrets = await _secrets.myJDownloader(id);
        if (secrets == null) throw const SignInNeeded();
        return JDownloaderClient.myJDownloader(
          serverId: id,
          connection: connection,
          secrets: secrets,
          appKey: peercatIdentifier,
          uniqueName: _profiles()
              .map((other) => other.connection)
              .whereType<MyJDownloaderConnection>()
              .every(
                (other) =>
                    other.deviceId == connection.deviceId ||
                    other.deviceName != connection.deviceName,
              ),
          onSecretsChanged: (renewed) =>
              _secrets.setMyJDownloader(id, renewed).ignore(),
        );
      case final JDownloaderLocalConnection connection:
        return JDownloaderClient.local(
          serverId: id,
          connection: connection,
          password: password ?? await _secrets.password(id),
        );
      case DemoConnection(:final server):
        return DemoClient(serverId: id, server: server);
    }
  }
}

/// Creates the clients of server profiles.
final clientFactoryProvider = Provider<ClientFactory>(
  (ref) => StoredSecretsClientFactory(
    ref.watch(secretStoreProvider),
    () => ref.read(profilesProvider),
  ),
);
