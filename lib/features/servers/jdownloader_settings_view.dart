import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/number_stepper.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server_settings.dart';
import 'package:peercat/features/servers/daemon_settings_view.dart';
import 'package:peercat/features/servers/server_settings_page.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// JDownloader's simultaneous downloads, speed limit, reconnection and
/// clipboard monitoring.
class GeneralPart extends ConsumerWidget {
  /// Creates the part.
  ///
  /// [id] the server profile's id.
  /// [settings] JDownloader's settings.
  const new({required this.id, required this.settings, super.key});

  /// The server profile's id.
  final String id;

  /// JDownloader's settings.
  final JDownloaderSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final o = settings.options;
    void set(JDownloaderOptions options) =>
        applySettings(context, ref, id, SetJDownloaderOptions(options));
    final desktop = AppLayout.of(context).isDesktop;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        if (!desktop) ...[
          const SharedSettingsNote(),
          const SizedBox(height: Spacing.cardGap),
        ] else
          const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            StepperRow(
              icon: Symbols.download_rounded,
              title: strings.simultaneousDownloads,
              stepper: NumberStepper(
                value: o.simultaneousDownloads ?? 1,
                format: (value) => '$value',
                min: 1,
                max: 20,
                onChanged: (value) => set(
                  JDownloaderOptions(simultaneousDownloads: value.toInt()),
                ),
              ),
            ),
            StepperRow(
              icon: Symbols.dns_rounded,
              title: strings.perHostDownloads,
              stepper: NumberStepper(
                value: o.perHostDownloads ?? 0,
                format: (value) => value == 0 ? strings.noLimitValue : '$value',
                max: 20,
                onChanged: (value) =>
                    set(JDownloaderOptions(perHostDownloads: value.toInt())),
              ),
            ),
            SpeedLimitRow(
              icon: const Icon(Symbols.speed_rounded),
              title: strings.speedLimit,
              limited: o.speedLimited ?? false,
              limit: o.speedLimit ?? 0,
              onLimited: (value) =>
                  set(JDownloaderOptions(speedLimited: value)),
              onLimit: (value) => set(JDownloaderOptions(speedLimit: value)),
            ),
          ],
        ),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            ListTile(
              leading: const Icon(Symbols.router_rounded),
              title: Text(strings.reconnect),
              subtitle: Text(strings.reconnectHint),
              trailing: FilledButton.tonal(
                onPressed: () => unawaited(_reconnect(context, ref)),
                child: Text(strings.reconnectNow),
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.autorenew_rounded),
              title: Text(strings.autoReconnect),
              subtitle: Text(strings.autoReconnectHint),
              value: o.autoReconnect ?? false,
              onChanged: (value) =>
                  set(JDownloaderOptions(autoReconnect: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.content_paste_search_rounded),
              title: Text(strings.clipboardMonitoring),
              subtitle: Text(strings.clipboardMonitoringHint),
              value: o.clipboardMonitoring ?? false,
              onChanged: (value) =>
                  set(JDownloaderOptions(clipboardMonitoring: value)),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _reconnect(BuildContext context, WidgetRef ref) async {
    final strings = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.reconnectTitle),
        content: Text(strings.reconnectBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.reconnectNow),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await changeSettings(context, ref, id, const ReconnectNow());
  }
}
