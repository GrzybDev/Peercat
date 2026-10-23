import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/transfer_list.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Opens the filters as a sheet on a phone and a dialog on a desktop; they
/// apply at once, so the list behind changes while they are chosen.
///
/// [context] a context under the app.
Future<void> showFilterSheet(BuildContext context) =>
    _showPanel(context, (_) => const FilterPanel());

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

/// The filters with the number of items behind each value.
class FilterPanel extends ConsumerWidget {
  /// Creates the panel.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final filter = ref.watch(transferFilterProvider);
    final notifier = ref.read(transferFilterProvider.notifier);
    final sessions = ref.watch(allSessionsProvider);
    final items = [for (final (_, s) in sessions) ...s.items.values];
    final shown = ref.watch(listingProvider(null).select((l) => l.ids.length));
    int count(bool Function(DownloadItem item) test) =>
        items.where(test).length;

    final labels = {for (final item in items) ...item.labels}.toList()..sort();
    final trackers = <String, bool>{};
    final hosts = <String, bool>{};
    for (final item in items) {
      final problem = problemOf(item);
      switch (item.extras) {
        case TorrentExtras(:final trackerHost?):
          trackers[trackerHost] =
              (trackers[trackerHost] ?? false) || problem == .tracker;
        case PackageExtras(hosts: final names):
          for (final host in names) {
            hosts[host] = (hosts[host] ?? false) || problem == .offline;
          }
        case TorrentExtras():
      }
    }
    final folders = groupBy(
      items.where((item) => item.savePath != null),
      (item) => '${item.id.serverId}|${item.savePath}',
    );

    Widget chip(
      String label,
      int count, {
      required bool selected,
      required VoidCallback onTap,
      Widget? avatar,
      IconData? icon,
    }) => FilterChip(
      selected: selected,
      showCheckmark: true,
      avatar: avatar ?? (icon == null ? null : Icon(icon)),
      label: Text('$label  $count'),
      onSelected: (_) => onTap(),
    );

    Widget wrap(List<Widget> chips) =>
        Wrap(spacing: 8, runSpacing: 8, children: chips);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
          child: Row(
            children: [
              Expanded(child: Text(strings.filters, style: text.headlineSmall)),
              TextButton(onPressed: notifier.clear, child: Text(strings.clear)),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            primary: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Overline(strings.filterState, note: strings.filterStateNote),
              wrap([
                for (final state in StateFilter.values)
                  if (!state.onlyWhenUsed ||
                      count(state.matches) > 0 ||
                      filter.states.contains(state))
                    chip(
                      stateFilterName(strings, state),
                      count(state.matches),
                      selected: filter.states.contains(state),
                      onTap: () => notifier.toggleState(state),
                    ),
              ]),
              if (sessions.length > 1) ...[
                Overline(strings.filterServer),
                wrap([
                  for (final (profile, session) in sessions)
                    chip(
                      profile.name,
                      session.items.length,
                      avatar: Monogram(profile),
                      selected: filter.servers.contains(profile.id),
                      onTap: () => notifier.toggleServer(profile.id),
                    ),
                ]),
              ],
              Overline(strings.filterKind),
              _KindTiles(
                filter: filter,
                torrents: count((i) => ItemKind.of(i) == .torrent),
                packages: count((i) => ItemKind.of(i) == .hosting),
              ),
              if (labels.isNotEmpty ||
                  items.any((i) => i.extras is TorrentExtras)) ...[
                Overline(strings.filterLabels, note: strings.filterLabelsNote),
                wrap([
                  for (final label in labels)
                    chip(
                      label,
                      count((i) => i.labels.contains(label)),
                      icon: Symbols.sell_rounded,
                      selected: filter.labels.contains(label),
                      onTap: () => notifier.toggleLabel(label),
                    ),
                  chip(
                    strings.noLabel,
                    count((i) => i.extras is TorrentExtras && i.labels.isEmpty),
                    icon: Symbols.label_off_rounded,
                    selected: filter.labels.contains(''),
                    onTap: () => notifier.toggleLabel(''),
                  ),
                ]),
              ],
              if (trackers.isNotEmpty || hosts.isNotEmpty) ...[
                Overline(strings.filterTrackers),
                wrap([
                  for (final MapEntry(key: host, value: failing) in {
                    ...trackers,
                    ...hosts,
                  }.entries.sortedBy((e) => e.key))
                    chip(
                      host,
                      count((i) => hostsOf(i).contains(host)),
                      icon: failing
                          ? (trackers.containsKey(host)
                                ? Symbols.warning_rounded
                                : Symbols.link_off_rounded)
                          : null,
                      selected: filter.hosts.contains(host),
                      onTap: () => notifier.toggleHost(host),
                    ),
                ]),
              ],
              if (folders.isNotEmpty) ...[
                Overline(strings.filterFolders),
                GroupCard(
                  children: [
                    for (final MapEntry(key: folder, value: inFolder)
                        in folders.entries.sortedBy((e) => e.key))
                      CheckboxListTile(
                        value: filter.folders.contains(folder),
                        onChanged: (_) => notifier.toggleFolder(folder),
                        controlAffinity: .leading,
                        title: Text(
                          folder.split('|').last,
                          style: PeercatTypography.mono.copyWith(
                            color: colors.ink,
                          ),
                        ),
                        subtitle: switch (sessions.firstWhereOrNull(
                          (s) => s.$1.id == folder.split('|').first,
                        )) {
                          (final profile, _) => Row(
                            spacing: 5,
                            children: [Monogram(profile), Text(profile.name)],
                          ),
                          null => null,
                        },
                        secondary: Text('${inFolder.length}'),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                child: Text(strings.showResults(shown)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _KindTiles extends ConsumerWidget {
  const new({
    required this.filter,
    required this.torrents,
    required this.packages,
  });

  final TransferFilter filter;
  final int torrents;
  final int packages;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final notifier = ref.read(transferFilterProvider.notifier);
    // Both tiles lit stand for no filter.
    final all = filter.kinds.isEmpty;
    return Row(
      spacing: 8,
      children: [
        for (final (kind, icon, title, subtitle) in [
          (
            ItemKind.torrent,
            Symbols.hub_rounded,
            strings.kindTorrent,
            strings.kindTorrentCount(torrents),
          ),
          (
            ItemKind.hosting,
            Symbols.cloud_download_rounded,
            strings.kindHosting,
            strings.kindHostingCount(packages),
          ),
        ])
          Expanded(
            child: ChoiceTiles<ItemKind>(
              selected: all || filter.kinds.contains(kind) ? kind : null,
              onSelected: (_) {
                if (all) {
                  notifier.toggleKind(kind == .torrent ? .hosting : .torrent);
                } else {
                  notifier.toggleKind(kind);
                }
              },
              choices: [
                Choice(
                  value: kind,
                  icon: icon,
                  title: title,
                  subtitle: subtitle,
                ),
              ],
            ),
          ),
      ],
    );
  }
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
