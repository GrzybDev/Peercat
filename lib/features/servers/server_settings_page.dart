import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/app/widgets/turtle_icon.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server_settings.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/servers/daemon_settings_view.dart';
import 'package:peercat/features/servers/jdownloader_settings_view.dart';
import 'package:peercat/features/servers/server_settings_provider.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// A part of a server's settings: a page of its own on a phone, an entry of
/// the side list on a desktop.
enum SettingsPart {
  /// A daemon's folders, `.part` files and starting.
  downloading,

  /// A daemon's speed limits and the slow mode.
  speed,

  /// How many torrents a daemon runs at once.
  queue,

  /// When a daemon stops seeding.
  seeding,

  /// A daemon's port, encryption and peer protocols.
  network,

  /// The addresses a daemon refuses.
  blocklist,

  /// The scripts a daemon runs.
  scripts,

  /// The trackers a daemon adds to public torrents.
  trackers,

  /// What a daemon tells about itself.
  info,

  /// JDownloader's downloads, limit, reconnection and clipboard.
  general,

  /// JDownloader's premium accounts.
  accounts;

  /// The parts a server's settings have.
  ///
  /// [settings] the settings.
  static List<SettingsPart> of(ServerSettings settings) => switch (settings) {
    DaemonSettings(:final options) => [
      .downloading,
      .speed,
      .queue,
      .seeding,
      .network,
      .blocklist,
      .scripts,
      if (options.defaultTrackers != null) .trackers,
      .info,
    ],
    JDownloaderSettings() => const [.general, .accounts],
  };

  /// The part's name.
  ///
  /// [strings] the texts of the user's language.
  String title(AppLocalizations strings) => switch (this) {
    .downloading => strings.daemonDownloading,
    .speed => strings.daemonSpeed,
    .queue => strings.daemonQueue,
    .seeding => strings.daemonSeeding,
    .network => strings.daemonNetwork,
    .blocklist => strings.daemonBlocklist,
    .scripts => strings.daemonScripts,
    .trackers => strings.daemonTrackers,
    .info => strings.daemonInfo,
    .general => strings.jdGeneral,
    .accounts => strings.jdAccounts,
  };

  /// The part's name as the title of its own page.
  ///
  /// [strings] the texts of the user's language.
  String pageTitle(AppLocalizations strings) =>
      this == .speed ? strings.daemonSpeedPage : title(strings);

  /// The part's icon.
  ///
  /// [size] the icon's size.
  Widget icon({double size = 24}) => this == .speed
      ? TurtleIcon(size: size)
      : Icon(switch (this) {
          .downloading => Symbols.download_rounded,
          .queue => Symbols.format_list_numbered_rounded,
          .seeding => Symbols.upload_rounded,
          .network => Symbols.lan_rounded,
          .blocklist => Symbols.block_rounded,
          .scripts => Symbols.terminal_rounded,
          .trackers => Symbols.campaign_rounded,
          .info => Symbols.info_rounded,
          .general => Symbols.tune_rounded,
          .accounts => Symbols.verified_rounded,
          .speed => Symbols.speed_rounded,
        }, size: size);
}

/// A server's own settings, which every program using the server shares; on
/// a phone a list that opens each part, on a desktop the parts beside their
/// list.
class ServerSettingsPage extends ConsumerWidget {
  /// Creates the page.
  ///
  /// [id] the server profile's id.
  /// [part] the part shown, or null for the start of the settings.
  const new({required this.id, this.part, super.key});

  /// The server profile's id.
  final String id;

  /// The part shown, or null for the start of the settings.
  final SettingsPart? part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final settings = ref.watch(serverSettingsProvider(id));
    final desktop = AppLayout.of(context).isDesktop;
    final part = this.part;
    final title = part != null && !desktop
        ? part.pageTitle(strings)
        : strings.serverSettings;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.back,
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/servers'),
          icon: const Icon(Symbols.arrow_back_rounded),
        ),
        title: _Title(id: id, title: title),
      ),
      body: AnimatedSwitcher(
        duration: motion(context, Motion.toggle),
        // An error keeps the earlier settings, which are stale once the
        // server is away.
        child: switch (settings) {
          AsyncError(:final error) => _Unavailable(id: id, error: error),
          AsyncValue(:final ServerSettings value) when desktop => _DesktopParts(
            id: id,
            settings: value,
            part: part,
          ),
          AsyncValue(:final ServerSettings value) => ListView(
            key: ValueKey(part),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              if (part == null && value is DaemonSettings)
                _PartList(id: id, settings: value)
              else
                PartBody(id: id, settings: value, part: part ?? .general),
            ],
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _Title extends ConsumerWidget {
  const new({required this.id, required this.title});

  final String id;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final name = ref.watch(
      profilesProvider.select(
        (profiles) => profiles.firstWhereOrNull((p) => p.id == id)?.name,
      ),
    );
    final info = ref.watch(sessionProvider(id).select((s) => s.info));
    return Column(
      crossAxisAlignment: .start,
      children: [
        Text(title),
        Text(
          [?name, if (info != null) programVersion(strings, info)].join(' · '),
          style: text.bodySmall!.copyWith(color: colors.muted),
        ),
      ],
    );
  }
}

/// The daemon's parts, each with its current values in its subtitle, and the
/// links to the server's connection and statistics.
class _PartList extends StatelessWidget {
  const new({required this.id, required this.settings});

  final String id;
  final DaemonSettings settings;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SharedSettingsNote(),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            for (final part in SettingsPart.of(settings))
              ListTile(
                leading: part.icon(),
                title: Text(part.title(strings)),
                subtitle: Text(partSummary(context, part, settings)),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => context.go('/servers/$id/settings/${part.name}'),
              ),
          ],
        ),
        const SizedBox(height: Spacing.cardGap),
        _ServerLinks(id: id),
      ],
    );
  }
}

class _ServerLinks extends StatelessWidget {
  const new({required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return GroupCard(
      children: [
        ListTile(
          leading: const Icon(Symbols.edit_rounded),
          title: Text(strings.serverConnectionAndLook),
          subtitle: Text(strings.serverConnectionAndLookHint),
          trailing: const Icon(Symbols.chevron_right_rounded),
          onTap: () => context.go('/servers/$id/edit'),
        ),
        ListTile(
          leading: const Icon(Symbols.monitoring_rounded),
          title: Text(strings.serverStats),
          subtitle: Text(strings.serverStatsHint),
          trailing: const Icon(Symbols.chevron_right_rounded),
          onTap: () => context.go('/stats/servers/$id'),
        ),
      ],
    );
  }
}

/// The notice that changes reach every program using the server at once.
class SharedSettingsNote extends StatelessWidget {
  /// Creates the notice.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(Radii.group),
      ),
      child: Row(
        spacing: 12,
        children: [
          Icon(Symbols.sync_rounded, color: colors.accentText),
          Expanded(
            child: Text(
              AppLocalizations.of(context).serverSettingsShared,
              style: Theme.of(context).textTheme.bodySmall!
                  .copyWith(color: colors.accentText),
            ),
          ),
        ],
      ),
    );
  }
}

// On a desktop the parts switch in place, without a page transition.
class _DesktopParts extends StatefulWidget {
  const new({required this.id, required this.settings, required this.part});

  final String id;
  final ServerSettings settings;
  final SettingsPart? part;

  @override
  State<_DesktopParts> createState() => _DesktopPartsState();
}

class _DesktopPartsState extends State<_DesktopParts> {
  late SettingsPart _part =
      widget.part ?? SettingsPart.of(widget.settings).first;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final parts = SettingsPart.of(widget.settings);
    final part = parts.contains(_part) ? _part : parts.first;
    return Row(
      crossAxisAlignment: .stretch,
      children: [
        Material(
          color: colors.surface,
          child: SizedBox(
            width: 248,
            child: ListView(
              padding: const EdgeInsets.all(10),
              children: [
                for (final entry in parts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: ListTile(
                      dense: true,
                      selected: entry == part,
                      selectedTileColor: colors.accentSoft,
                      selectedColor: colors.accentText,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Radii.field),
                      ),
                      leading: entry.icon(size: 20),
                      title: Text(entry.title(strings)),
                      onTap: () => setState(() => _part = entry),
                    ),
                  ),
                const Divider(),
                ListTile(
                  dense: true,
                  leading: const Icon(Symbols.edit_rounded, size: 20),
                  title: Text(strings.serverConnectionAndLook),
                  trailing: const Icon(Symbols.arrow_outward_rounded, size: 16),
                  onTap: () => context.go('/servers/${widget.id}/edit'),
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Symbols.monitoring_rounded, size: 20),
                  title: Text(strings.serverStats),
                  trailing: const Icon(Symbols.arrow_outward_rounded, size: 16),
                  onTap: () => context.go('/stats/servers/${widget.id}'),
                ),
              ],
            ),
          ),
        ),
        VerticalDivider(width: 1, thickness: 1, color: colors.line),
        Expanded(
          child: AnimatedSwitcher(
            duration: motion(context, Motion.toggle * 2),
            child: ListView(
              key: ValueKey(part),
              padding: const EdgeInsets.fromLTRB(28, 22, 28, 28),
              children: [
                Align(
                  alignment: AlignmentDirectional.topStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        Text(part.title(strings), style: text.headlineSmall),
                        const SizedBox(height: 12),
                        const SharedSettingsNote(),
                        PartBody(
                          id: widget.id,
                          settings: widget.settings,
                          part: part,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The settings of one part.
class PartBody extends StatelessWidget {
  /// Creates the part.
  ///
  /// [id] the server profile's id.
  /// [settings] the server's settings.
  /// [part] the part.
  const new({
    required this.id,
    required this.settings,
    required this.part,
    super.key,
  });

  /// The server profile's id.
  final String id;

  /// The server's settings.
  final ServerSettings settings;

  /// The part.
  final SettingsPart part;

  @override
  Widget build(BuildContext context) => switch (settings) {
    final DaemonSettings settings => DaemonPart(
      id: id,
      settings: settings,
      part: part,
    ),
    final JDownloaderSettings settings =>
      part == .accounts
          ? AccountsPart(id: id, settings: settings)
          : GeneralPart(id: id, settings: settings),
  };
}

class _Unavailable extends ConsumerWidget {
  const new({required this.id, required this.error});

  final String id;
  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final connected = ref.watch(
      sessionProvider(id).select((state) => state.isConnected),
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: .min,
          spacing: 12,
          children: [
            Icon(Symbols.cloud_off_rounded, size: 40, color: colors.muted),
            Text(
              connected
                  ? strings.serverSettingsFailed
                  : strings.serverSettingsOffline,
              textAlign: .center,
              style: text.titleMedium,
            ),
            if (error case final ClientFailure failure when connected)
              Text(
                failureText(strings, failure),
                textAlign: .center,
                style: text.bodySmall!.copyWith(color: colors.muted),
              ),
            FilledButton.tonal(
              onPressed: () => connected
                  ? ref.invalidate(serverSettingsProvider(id))
                  : ref.read(sessionProvider(id).notifier).retryNow(),
              child: Text(strings.retry),
            ),
          ],
        ),
      ),
    );
  }
}

/// Carries out a change of a server's settings and says when the server
/// refused it, whose earlier values then come back.
///
/// [context] the page's context.
/// [ref] the page's providers.
/// [id] the server profile's id.
/// [command] the change.
///
/// Returns whether the server took the change.
Future<bool> changeSettings(
  BuildContext context,
  WidgetRef ref,
  String id,
  ClientCommand command,
) async {
  final strings = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(serverSettingsProvider(id).notifier).change(command);
    return true;
  } on ClientFailure catch (failure) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(strings.settingRefused(failureText(strings, failure))),
        ),
      );
    return false;
  }
}

/// Starts a change of a server's settings without waiting for it.
///
/// [context] the page's context.
/// [ref] the page's providers.
/// [id] the server profile's id.
/// [command] the change.
void applySettings(
  BuildContext context,
  WidgetRef ref,
  String id,
  ClientCommand command,
) => unawaited(changeSettings(context, ref, id, command));
