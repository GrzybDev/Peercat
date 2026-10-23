import 'package:animations/animations.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/state_glyph.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/details/collected_tabs.dart';
import 'package:peercat/features/details/details_actions.dart';
import 'package:peercat/features/details/package_tabs.dart';
import 'package:peercat/features/details/torrent_tabs.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_presentation.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The part of an item's details that is shown, fetched again after each
/// poll of its server; a new tab is fetched at once. A package waiting for a
/// start is fetched again only when it changes, as nothing moves meanwhile.
final FutureProviderFamily<ItemDetails, (ItemId, DetailsScope)>
detailsProvider = FutureProvider.autoDispose.family((ref, key) async {
  final (id, scope) = key;
  final session = sessionProvider(id.serverId);
  if (ref.watch(
    session.select((s) => s.items[id.nativeId]?.state == .collected),
  )) {
    ref.watch(session.select((s) => s.items[id.nativeId]));
  } else {
    ref.watch(session.select((s) => s.updatedAt));
  }
  return await ref.read(session.notifier).details(id, scope: scope);
});

/// A tab of the details.
enum DetailsTab {
  /// The numbers and facts.
  overview,

  /// The files of a torrent.
  files,

  /// The trackers of a torrent.
  trackers,

  /// The peers of a torrent.
  peers,

  /// The options of a torrent.
  options,

  /// The links of a package.
  links,

  /// The archives of a package.
  extraction,
}

/// The details of an item: a page on a phone, a panel beside or under the
/// list on a desktop.
class DetailsPage extends ConsumerStatefulWidget {
  /// Creates the details.
  ///
  /// [id] the item.
  /// [embedded] whether they sit in a desktop panel rather than on a page.
  /// [dense] whether the overview's facts stand side by side, for a wide
  /// and low panel.
  const new({
    required this.id,
    this.embedded = false,
    this.dense = false,
    super.key,
  });

  /// The item.
  final ItemId id;

  /// Whether they sit in a desktop panel rather than on a page.
  final bool embedded;

  /// Whether the overview's facts stand side by side.
  final bool dense;

  @override
  ConsumerState<DetailsPage> createState() => _DetailsPageState();
}

class _DetailsPageState extends ConsumerState<DetailsPage> {
  DetailsTab _tab = .overview;
  ItemDetails? _shown;
  bool _forward = true;

  @override
  void didUpdateWidget(DetailsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) _tab = .overview;
  }

  void _select(DetailsTab tab, List<DetailsTab> tabs) {
    if (tab == _tab) return;
    setState(() {
      _forward = tabs.indexOf(tab) > tabs.indexOf(_tab);
      _tab = tab;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final id = widget.id;
    final item = ref.watch(
      sessionProvider(id.serverId).select((s) => s.items[id.nativeId]),
    );
    // An item that leaves its list, as a started package of JDownloader's
    // link grabber does, closes its page rather than leave it empty.
    ref.listen(
      sessionProvider(id.serverId)
          .select((s) => s.items.containsKey(id.nativeId)),
      (had, has) {
        if (had == true && !has && !widget.embedded) _close();
      },
    );
    if (item == null) {
      return Scaffold(
        appBar: widget.embedded ? null : AppBar(),
        body: const SizedBox.shrink(),
      );
    }
    final torrent = item.extras is TorrentExtras;
    final waiting = item.state == .collected;
    final tabs = torrent
        ? const [
            DetailsTab.overview,
            DetailsTab.files,
            DetailsTab.trackers,
            DetailsTab.peers,
            DetailsTab.options,
          ]
        : waiting
        ? const [DetailsTab.overview, DetailsTab.links]
        : const [DetailsTab.overview, DetailsTab.links, DetailsTab.extraction];
    final tab = tabs.contains(_tab) ? _tab : DetailsTab.overview;
    final scope = switch (tab) {
      .overview || .options when torrent => DetailsScope.overview,
      .files => DetailsScope.files,
      .trackers => DetailsScope.trackers,
      .peers => DetailsScope.peers,
      _ => DetailsScope.all,
    };
    // A new tab shows what the last one fetched until its own part arrives.
    final details = _shown =
        ref.watch(detailsProvider((id, scope))).value ?? _shown;
    final counts = _counts(item, details);
    final body = PageTransitionSwitcher(
      duration: motion(context, Motion.sheetIn),
      reverse: !_forward,
      transitionBuilder: (child, primary, secondary) => SharedAxisTransition(
        animation: primary,
        secondaryAnimation: secondary,
        transitionType: .horizontal,
        fillColor: colors.bg,
        child: child,
      ),
      child: Material(
        key: ValueKey((id, tab)),
        type: MaterialType.transparency,
        child: switch (tab) {
          .overview when torrent => TorrentOverview(
            item: item,
            details: details,
            dense: widget.dense,
          ),
          .overview when waiting => CollectedOverview(
            item: item,
            details: details,
            embedded: widget.embedded,
            dense: widget.dense,
          ),
          .overview => PackageOverview(item: item, details: details),
          .files => TorrentFiles(item: item, details: details),
          .trackers => TorrentTrackers(item: item, details: details),
          .peers => TorrentPeers(item: item, details: details),
          .options => TorrentOptionsTab(item: item, details: details),
          .links => PackageLinks(item: item, details: details),
          .extraction => PackageExtraction(item: item, details: details),
        },
      ),
    );
    return Scaffold(
      backgroundColor: colors.bg,
      appBar: widget.embedded
          ? null
          : AppBar(
              leading: IconButton(
                tooltip: strings.close,
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(Symbols.expand_more_rounded),
              ),
              actions: [
                if (item.extras case TorrentExtras()
                    when details is TorrentDetails)
                  IconButton(
                    tooltip: strings.actionCopyMagnet,
                    onPressed: () =>
                        DetailsActions(ref, context).copyMagnet(details),
                    icon: const Icon(Symbols.share_rounded),
                  ),
                IconButton(
                  tooltip: strings.actionMore,
                  onPressed: () =>
                      DetailsActions(ref, context).more(item, details),
                  icon: const Icon(Symbols.more_vert_rounded),
                ),
              ],
            ),
      body: GestureDetector(
        onHorizontalDragEnd: (drag) {
          final velocity = drag.primaryVelocity ?? 0;
          if (velocity.abs() < 400) return;
          final index = tabs.indexOf(tab) + (velocity < 0 ? 1 : -1);
          if (index >= 0 && index < tabs.length) _select(tabs[index], tabs);
        },
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            _Header(item: item, details: details, embedded: widget.embedded),
            _Tabs(
              tabs: tabs,
              selected: tab,
              counts: counts,
              onSelected: (tab) => _select(tab, tabs),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }

  // Sheets and dialogs opened from the page act on the item, so they close
  // with it.
  void _close() {
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator
        ..popUntil((top) => top == route)
        ..removeRoute(route);
    }
  }

  static Map<DetailsTab, int> _counts(
    DownloadItem item,
    ItemDetails? details,
  ) => switch (details) {
    TorrentDetails(:final files, :final trackers, :final peers) => {
      DetailsTab.files: files.length,
      DetailsTab.trackers: trackers.length,
      DetailsTab.peers: peers.length,
    },
    PackageDetails(:final archives) => {
      DetailsTab.links: switch (item.extras) {
        PackageExtras(:final links) => links.length,
        TorrentExtras() => 0,
      },
      DetailsTab.extraction: archives.length,
    },
    null => const {},
  };
}

class _Header extends ConsumerWidget {
  const new({
    required this.item,
    required this.details,
    required this.embedded,
  });

  final DownloadItem item;
  final ItemDetails? details;
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final profile = ref.watch(
      profilesProvider.select(
        (p) => p.firstWhereOrNull((p) => p.id == item.id.serverId),
      ),
    );
    final look = ItemPresentation.of(
      item,
      strings: AppLocalizations.of(context),
      formats: Formats.of(context),
      colors: colors,
      now: ref.read(clockProvider)(),
      relativeDates: ref.watch(settingsProvider.select((s) => s.relativeDates)),
    );
    final meta = text.bodySmall!.copyWith(color: colors.muted);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Spacing.phoneMargin,
        embedded ? 14 : 0,
        16,
        10,
      ),
      child: Row(
        crossAxisAlignment: .start,
        spacing: 12,
        children: [
          StateGlyph(
            look.glyphState,
            size: 40,
            style: look.styleOf(colors),
            label: look.glyphLabel ?? look.label,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              spacing: 6,
              children: [
                AnimatedSwitcher(
                  duration: motion(context, Motion.toggle),
                  child: SelectableText(
                    item.name,
                    key: ValueKey(item.name),
                    style: text.headlineSmall!.copyWith(fontSize: 19),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: .center,
                  children: [
                    if (profile != null)
                      Row(
                        mainAxisSize: .min,
                        spacing: 5,
                        children: [
                          Monogram(profile),
                          Text(profile.name, style: meta),
                        ],
                      ),
                    for (final label in item.labels)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: colors.sunk,
                          borderRadius: BorderRadius.circular(Radii.tag),
                        ),
                        child: Row(
                          mainAxisSize: .min,
                          spacing: 3,
                          children: [
                            Icon(
                              Symbols.sell_rounded,
                              size: 13,
                              color: colors.ink2,
                            ),
                            Text(
                              label,
                              style: meta.copyWith(
                                color: colors.ink2,
                                fontWeight: .w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    switch (item.extras) {
                      TorrentExtras(:final trackerHost?) => Text(
                        trackerHost,
                        style: meta,
                      ),
                      PackageExtras(:final hosts) => Text(
                        hosts.join(', '),
                        style: meta,
                      ),
                      TorrentExtras() => const SizedBox.shrink(),
                    },
                  ],
                ),
              ],
            ),
          ),
          if (embedded)
            IconButton(
              tooltip: AppLocalizations.of(context).actionMore,
              onPressed: () => DetailsActions(ref, context).more(item, details),
              icon: const Icon(Symbols.more_vert_rounded),
            ),
        ],
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  const new({
    required this.tabs,
    required this.selected,
    required this.counts,
    required this.onSelected,
  });

  final List<DetailsTab> tabs;
  final DetailsTab selected;
  final Map<DetailsTab, int> counts;
  final ValueChanged<DetailsTab> onSelected;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    String name(DetailsTab tab) => switch (tab) {
      .overview => strings.tabOverview,
      .files => strings.tabFiles,
      .trackers => strings.tabTrackers,
      .peers => strings.tabPeers,
      .options => strings.tabOptions,
      .links => strings.tabLinks,
      .extraction => strings.tabExtraction,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.line)),
      ),
      child: SingleChildScrollView(
        scrollDirection: .horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            for (final tab in tabs)
              InkWell(
                onTap: () => onSelected(tab),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 12, 10, 0),
                  child: Column(
                    children: [
                      Text.rich(
                        TextSpan(
                          text: name(tab),
                          children: [
                            if (counts[tab] case final count? when count > 0)
                              TextSpan(
                                text: ' $count',
                                style: text.bodySmall!.copyWith(
                                  color: colors.muted,
                                ),
                              ),
                          ],
                        ),
                        style: text.titleSmall!.copyWith(
                          fontSize: 14,
                          fontWeight: tab == selected ? .w700 : .w500,
                          color: tab == selected ? colors.ink : colors.muted,
                        ),
                      ),
                      const SizedBox(height: 10),
                      AnimatedContainer(
                        duration: motion(context, Motion.toggle),
                        height: 3,
                        width: tab == selected ? 48 : 0,
                        decoration: BoxDecoration(
                          color: colors.accent,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
