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
import 'package:peercat/core/format.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/details/details_actions.dart';
import 'package:peercat/features/details/package_tabs.dart';
import 'package:peercat/features/details/torrent_tabs.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_presentation.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// An item's details, fetched again after each poll of its server while
/// they are shown.
final FutureProviderFamily<ItemDetails, ItemId> detailsProvider = FutureProvider
    .autoDispose
    .family((ref, id) async {
      ref.watch(sessionProvider(id.serverId).select((s) => s.updatedAt));
      return await ref.read(sessionProvider(id.serverId).notifier).details(id);
    });

/// The details of an item: a page on a phone, a panel beside or under the
/// list on a desktop.
class DetailsPage extends ConsumerWidget {
  /// Creates the details.
  ///
  /// [id] the item.
  /// [embedded] whether they sit in a desktop panel rather than on a page.
  const new({required this.id, this.embedded = false, super.key});

  /// The item.
  final ItemId id;

  /// Whether they sit in a desktop panel rather than on a page.
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final item = ref.watch(
      sessionProvider(id.serverId).select((s) => s.items[id.nativeId]),
    );
    final details = ref.watch(detailsProvider(id)).value;
    if (item == null) {
      return Scaffold(
        appBar: embedded ? null : AppBar(),
        body: const SizedBox.shrink(),
      );
    }
    final torrent = item.extras is TorrentExtras;
    return Scaffold(
      backgroundColor: colors.bg,
      appBar: embedded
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
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          _Header(item: item, details: details, embedded: embedded),
          Expanded(
            child: torrent
                ? TorrentOverview(item: item, details: details)
                : PackageOverview(item: item, details: details),
          ),
        ],
      ),
    );
  }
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
          StateGlyph(look.glyphState, size: 40, style: look.styleOf(colors)),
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
