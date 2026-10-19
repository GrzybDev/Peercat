import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/domain/intake_item.dart';
import 'package:peercat/features/intake/intake_provider.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';

/// Checks of the system integration: autostart, file associations,
/// notifications, taskbar progress and links received from the system.
class IntegrationPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<IntegrationPage> createState() => _IntegrationPageState();
}

class _IntegrationPageState extends ConsumerState<IntegrationPage> {
  double _progress = 0;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final desktop = ref.watch(desktopServicesProvider);
    final autostart = desktop?.autostart;
    final received = ref.watch(intakeProvider);

    return Scaffold(
      appBar: AppBar(title: Text(strings.integrationTitle)),
      body: ListView(
        children: [
          if (autostart != null)
            SwitchListTile(
              title: Text(strings.autostartTitle),
              subtitle: Text(strings.autostartSubtitle),
              value: autostart.isEnabled,
              onChanged: (enabled) =>
                  setState(() => autostart.setEnabled(enabled: enabled)),
            ),
          if (desktop != null) ...[
            ListTile(
              title: Text(strings.associationsTitle),
              subtitle: Text(
                desktop.associations.isRegistered
                    ? strings.associationsRegistered
                    : strings.associationsNotRegistered,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => setState(
                      () => desktop.associations.register(
                        description: strings.appDescription,
                        magnetName: strings.intakeMagnet,
                        torrentName: strings.intakeTorrent,
                        containerName: strings.fileTypeContainer,
                      ),
                    ),
                    child: Text(strings.associationsRegister),
                  ),
                  OutlinedButton(
                    onPressed: () => unawaited(
                      desktop.associations.openDefaultAppsSettings(),
                    ),
                    child: Text(strings.associationsSetDefault),
                  ),
                ],
              ),
            ),
            ListTile(title: Text(strings.taskbarProgressTitle)),
            Slider(
              value: _progress,
              onChanged: (value) {
                setState(() => _progress = value);
                unawaited(
                  desktop.taskbar.setProgress(value == 0 ? null : value),
                );
              },
            ),
          ],
          ListTile(
            title: Text(strings.notificationTest),
            leading: const Icon(Icons.notifications_outlined),
            onTap: () => unawaited(_showTestNotification(strings)),
          ),
          const Divider(),
          ListTile(title: Text(strings.receivedTitle)),
          if (received.isEmpty)
            ListTile(subtitle: Text(strings.receivedEmpty))
          else
            for (final item in received.reversed)
              ListTile(
                dense: true,
                title: Text(_kindOf(item, strings)),
                subtitle: Text(
                  switch (item) {
                    MagnetLink(:final uri) => uri.toString(),
                    TorrentFile(:final path) ||
                    ContainerFile(:final path) => path,
                  },
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _showTestNotification(AppLocalizations strings) async {
    final notifications = ref.read(notificationServiceProvider);
    if (!await notifications.requestPermission()) return;
    await notifications.show(
      id: 1,
      title: strings.notificationFinishedTitle,
      body: strings.notificationFinishedBody('ubuntu-26.04-desktop-amd64.iso'),
    );
  }

  static String _kindOf(IntakeItem item, AppLocalizations strings) =>
      switch (item) {
        MagnetLink() => strings.intakeMagnet,
        TorrentFile() => strings.intakeTorrent,
        ContainerFile(:final type) => strings.intakeContainer(type.name),
      };
}
