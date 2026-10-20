import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Opens the sort and view choices.
///
/// [context] a context under the app.
Future<void> showSortSheet(BuildContext context) =>
    _showPanel(context, (_) => const _SortPanel());

Future<void> _showPanel(BuildContext context, WidgetBuilder builder) {
  if (AppLayout.of(context).isDesktop) {
    return showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 720),
          child: builder(context),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, controller) => PrimaryScrollController(
        controller: controller,
        child: builder(context),
      ),
    ),
  );
}

class _SortPanel extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final settings = ref.watch(settingsProvider);
    void update(AppSettings Function(AppSettings s) change) =>
        ref.read(settingsProvider.notifier).update(change);
    final keys = {
      SortKey.attention: strings.sortAttention,
      SortKey.name: strings.sortName,
      SortKey.progress: strings.sortProgress,
      SortKey.downloadSpeed: strings.sortDownload,
      SortKey.uploadSpeed: strings.sortUpload,
      SortKey.eta: strings.sortEta,
      SortKey.ratio: strings.sortRatio,
      SortKey.size: strings.sortSize,
      SortKey.added: strings.sortAdded,
      SortKey.queue: strings.sortQueue,
    };
    return ListView(
      primary: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 4),
          child: Text(strings.sortAndView, style: text.headlineSmall),
        ),
        Overline(strings.sortBy),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final MapEntry(:key, :value) in keys.entries)
              ChoiceChip(
                selected: settings.sort == key,
                showCheckmark: true,
                label: Text(value),
                onSelected: (_) => update((s) => s.copyWith(sort: key)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        ChoiceTiles<bool>(
          selected: settings.descending,
          onSelected: (value) => update((s) => s.copyWith(descending: value)),
          choices: [
            Choice(
              value: true,
              icon: Symbols.arrow_downward_rounded,
              title: strings.descending,
              subtitle: strings.descendingHint,
            ),
            Choice(
              value: false,
              icon: Symbols.arrow_upward_rounded,
              title: strings.ascending,
            ),
          ],
        ),
        Overline(strings.rowDensity),
        ChoiceTiles<Density>(
          selected: settings.density,
          onSelected: (value) => update((s) => s.copyWith(density: value)),
          choices: [
            Choice(
              value: .compact,
              icon: Symbols.density_small_rounded,
              title: strings.densityCompact,
              subtitle: strings.densityLines(1),
            ),
            Choice(
              value: .standard,
              icon: Symbols.density_medium_rounded,
              title: strings.densityStandard,
              subtitle: strings.densityLines(2),
            ),
            Choice(
              value: .detailed,
              icon: Symbols.density_large_rounded,
              title: strings.densityDetailed,
              subtitle: strings.densityLines(3),
            ),
          ],
        ),
        Overline(strings.group),
        ChoiceTiles<Grouping>(
          selected: settings.grouping,
          onSelected: (value) => update((s) => s.copyWith(grouping: value)),
          choices: [
            Choice(
              value: .none,
              icon: Symbols.view_agenda_rounded,
              title: strings.groupNone,
            ),
            Choice(
              value: .server,
              icon: Symbols.dns_rounded,
              title: strings.groupServer,
            ),
            Choice(
              value: .label,
              icon: Symbols.sell_rounded,
              title: strings.groupLabel,
            ),
          ],
        ),
      ],
    );
  }
}
