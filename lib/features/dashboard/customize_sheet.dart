import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Shows the sheet that chooses the start screen and orders, shows or hides
/// the dashboard's sections.
///
/// [context] a context under the app's navigator.
Future<void> showCustomizeSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => const _CustomizeSheet(),
    );

/// The name and a short description of a dashboard section.
///
/// [strings] the texts of the user's language.
/// [section] the section.
(String, String) sectionTexts(
  AppLocalizations strings,
  DashboardSection section,
) => switch (section) {
  .speed => (strings.sectionSpeedChart, strings.sectionSpeedHint),
  .attention => (strings.sectionAttention, strings.sectionAttentionHint),
  .active => (strings.sectionActive, strings.sectionActiveHint),
  .servers => (strings.sectionServers, strings.sectionServersHint),
  .finished => (strings.sectionFinished, strings.sectionFinishedHint),
  .quickAdd => (strings.sectionQuickAdd, strings.sectionQuickAddHint),
};

IconData _iconOf(DashboardSection section) => switch (section) {
  .speed => Symbols.monitoring_rounded,
  .attention => Symbols.notification_important_rounded,
  .active => Symbols.bolt_rounded,
  .servers => Symbols.dns_rounded,
  .finished => Symbols.task_alt_rounded,
  .quickAdd => Symbols.add_circle_rounded,
};

class _CustomizeSheet extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.customizeDashboard,
                      style: text.headlineSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: strings.close,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Symbols.close_rounded),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  Overline(strings.startScreen),
                  ChoiceTiles<StartScreen>(
                    selected: settings.startScreen,
                    onSelected: (screen) =>
                        notifier.update((s) => s.copyWith(startScreen: screen)),
                    choices: [
                      Choice(
                        value: .dashboard,
                        icon: Symbols.space_dashboard_rounded,
                        title: strings.navDashboard,
                        subtitle: strings.startDashboardHint,
                      ),
                      Choice(
                        value: .transfers,
                        icon: Symbols.swap_vert_rounded,
                        title: strings.navTransfers,
                        subtitle: strings.startTransfersHint,
                      ),
                    ],
                  ),
                  Overline(
                    strings.dashboardSections,
                    note: strings.dashboardSectionsHint,
                  ),
                  GroupCard(
                    children: [
                      ReorderableListView(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        onReorderItem: (from, to) => notifier.update((s) {
                          final order = [...s.sections];
                          order.insert(to, order.removeAt(from));
                          return s.copyWith(sections: order);
                        }),
                        children: [
                          for (final (index, section)
                              in settings.sections.indexed)
                            _SectionRow(
                              key: ValueKey(section),
                              index: index,
                              section: section,
                              shown: !settings.hiddenSections.contains(section),
                              onShown: (shown) => notifier.update(
                                (s) => s.copyWith(
                                  hiddenSections: shown
                                      ? s.hiddenSections.difference({section})
                                      : {...s.hiddenSections, section},
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => notifier.update(
                      (s) => s.copyWith(
                        startScreen: const AppSettings().startScreen,
                        sections: const AppSettings().sections,
                        hiddenSections: const AppSettings().hiddenSections,
                      ),
                    ),
                    child: Text(strings.restoreDefaults),
                  ),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(strings.done),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.line),
          ],
        ),
      ),
    );
  }
}

class _SectionRow extends StatelessWidget {
  const new({
    required this.index,
    required this.section,
    required this.shown,
    required this.onShown,
    super.key,
  });

  final int index;
  final DashboardSection section;
  final bool shown;
  final ValueChanged<bool> onShown;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final (title, hint) = sectionTexts(strings, section);
    // What needs a person is never hidden; it shows only while something
    // waits.
    final always = section == .attention;
    return Material(
      type: .transparency,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 4, end: 12),
        leading: Row(
          mainAxisSize: .min,
          children: [
            ReorderableDragStartListener(
              index: index,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  Symbols.drag_indicator_rounded,
                  color: colors.muted,
                ),
              ),
            ),
            Icon(_iconOf(section)),
          ],
        ),
        title: Text(title),
        subtitle: Text(hint),
        trailing: always
            ? StatusPill(strings.always, icon: Symbols.lock_rounded)
            : Switch(value: shown, onChanged: onShown),
      ),
    );
  }
}
