import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show AsyncNotifierProviderFamily;
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server_settings.dart';
import 'package:peercat/features/sessions/session.dart';

/// A server's own settings while a page shows them, by profile id; read
/// again once the server is connected.
final AsyncNotifierProviderFamily<
  ServerSettingsNotifier,
  ServerSettings,
  String
>
serverSettingsProvider = AsyncNotifierProvider.autoDispose.family(
  ServerSettingsNotifier.new,
);

/// Reads a server's own settings and changes them.
class ServerSettingsNotifier extends AsyncNotifier<ServerSettings> {
  /// Creates the notifier.
  ///
  /// [serverId] the server profile's id.
  new(this.serverId);

  /// The server profile's id.
  final String serverId;

  @override
  Future<ServerSettings> build() async {
    final connected = ref.watch(
      sessionProvider(serverId).select((state) => state.isConnected),
    );
    if (!connected) throw const Unreachable('Not connected');
    return await _source.settings();
  }

  /// The connected client, for what only some servers can tell.
  DownloadClient? get client =>
      ref.read(sessionProvider(serverId).notifier).client;

  SettingsSource get _source => switch (client) {
    final SettingsSource source => source,
    _ => throw const Unreachable('Not connected'),
  };

  /// Carries out a change and shows the changed options at once; the
  /// server's own values follow, and a refusal brings back the earlier ones
  /// and throws, as does a server that is away.
  ///
  /// [command] the change.
  Future<void> change(ClientCommand command) async {
    // The session would hold the change until the server is back, while
    // the page could only report it as refused.
    if (!ref.read(sessionProvider(serverId)).isConnected) {
      throw const Unreachable('Not connected');
    }
    final before = state.value;
    if (before != null) {
      state = AsyncData(switch ((before, command)) {
        (final DaemonSettings settings, SetDaemonOptions(:final options)) =>
          settings.merge(options),
        (
          final JDownloaderSettings settings,
          SetJDownloaderOptions(:final options),
        ) =>
          settings.merge(options),
        _ => before,
      });
    }
    try {
      await ref.read(sessionProvider(serverId).notifier).execute(command);
      // Leaving the page disposes the settings while the server works.
      if (!ref.mounted) return;
      final settings = await _source.settings();
      if (ref.mounted) state = AsyncData(settings);
    } on Object {
      if (before != null && ref.mounted) state = AsyncData(before);
      rethrow;
    }
  }
}
