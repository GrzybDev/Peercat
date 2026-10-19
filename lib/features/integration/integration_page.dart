import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/domain/intake_item.dart';
import 'package:peercat/features/intake/intake_provider.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Checks of the system integration: links received from the system.
class IntegrationPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final received = ref.watch(intakeProvider);

    return Scaffold(
      appBar: AppBar(title: Text(strings.integrationTitle)),
      body: ListView(
        children: [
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

  static String _kindOf(IntakeItem item, AppLocalizations strings) =>
      switch (item) {
        MagnetLink() => strings.intakeMagnet,
        TorrentFile() => strings.intakeTorrent,
        ContainerFile(:final type) => strings.intakeContainer(type.name),
      };
}
