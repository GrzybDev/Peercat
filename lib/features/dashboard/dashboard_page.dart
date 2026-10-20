import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/cat_logo.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/features/dashboard/first_run.dart';
import 'package:peercat/features/dashboard/server_card.dart';
import 'package:peercat/features/servers/server_wizard.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The start screen: what happens now on every server.
class DashboardPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final profiles = ref.watch(profilesProvider);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: Spacing.phoneMargin,
        title: Row(
          spacing: 10,
          children: [
            const CatLogo(size: 30),
            Text(profiles.isEmpty ? strings.appTitle : strings.navDashboard),
          ],
        ),
      ),
      body: profiles.isEmpty
          ? FirstRun(onTryDemo: () => addDemoServers(ref, strings))
          : ListView.separated(
              padding: const EdgeInsets.all(Spacing.phoneMargin),
              itemCount: profiles.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: Spacing.cardGap),
              itemBuilder: (context, index) => ServerCard(profiles[index]),
            ),
    );
  }
}
