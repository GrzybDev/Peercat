import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server_settings.dart';
import 'package:peercat/features/servers/server_settings_page.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The current values of a daemon's part, for its row in the list.
///
/// [context] a context under the app's localisations.
/// [part] the part.
/// [settings] the daemon's settings.
String partSummary(
  BuildContext context,
  SettingsPart part,
  DaemonSettings settings,
) {
  final strings = AppLocalizations.of(context);
  final o = settings.options;
  final parts = switch (part) {
    .downloading => [if (o.renamePartialFiles ?? false) strings.partFiles],
  };
  return parts.join(' · ');
}

/// The settings of one part of a Transmission daemon.
class DaemonPart extends ConsumerWidget {
  /// Creates the part.
  ///
  /// [id] the server profile's id.
  /// [settings] the daemon's settings.
  /// [part] the part.
  const new({
    required this.id,
    required this.settings,
    required this.part,
    super.key,
  });

  /// The server profile's id.
  final String id;

  /// The daemon's settings.
  final DaemonSettings settings;

  /// The part.
  final SettingsPart part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void set(DaemonOptions options) =>
        applySettings(context, ref, id, SetDaemonOptions(options));
    return switch (part) {
      .downloading => _Downloading(id: id, settings: settings, set: set),
    };
  }
}

typedef _Set = void Function(DaemonOptions options);

/// The `.part` extension of unfinished files, the start of added torrents
/// and the trash for watched `.torrent` files.
class _Downloading extends ConsumerWidget {
  const new({required this.id, required this.settings, required this.set});

  final String id;
  final DaemonSettings settings;
  final _Set set;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final o = settings.options;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            SwitchListTile(
              secondary: const Icon(Symbols.extension_rounded),
              title: Text(strings.partExtension),
              subtitle: Text(strings.partExtensionHint),
              value: o.renamePartialFiles ?? false,
              onChanged: (value) =>
                  set(DaemonOptions(renamePartialFiles: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.play_circle_rounded),
              title: Text(strings.startAdded),
              subtitle: Text(strings.startAddedHint),
              value: o.startAddedTorrents ?? false,
              onChanged: (value) =>
                  set(DaemonOptions(startAddedTorrents: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.delete_sweep_rounded),
              title: Text(strings.trashTorrents),
              subtitle: Text(strings.trashTorrentsHint),
              value: o.trashOriginalTorrentFiles ?? false,
              onChanged: (value) =>
                  set(DaemonOptions(trashOriginalTorrentFiles: value)),
            ),
          ],
        ),
      ],
    );
  }
}
