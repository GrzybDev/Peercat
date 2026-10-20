import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_row.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The items of one server, or of all servers for null, as a lazy list with
/// fixed row heights.
class TransferList extends ConsumerWidget {
  /// Creates the list.
  ///
  /// [scope] the server, or null for all servers.
  const new({this.scope, super.key});

  /// The server, or null for all servers.
  final String? scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listing = ref.watch(listingProvider(scope));
    final density = ref.watch(settingsProvider.select((s) => s.density));
    final servers = ref.watch(profilesProvider.select((p) => p.length));
    final rows = listing.rows;
    if (rows.isEmpty) return const _EmptyList();
    final extent = rowExtent(density);
    return CustomScrollView(
      slivers: [
        SliverVariedExtentList.builder(
          itemCount: rows.length,
          itemExtentBuilder: (index, _) =>
              index < rows.length && rows[index] is ListingGroup
              ? 40
              : extent + 1,
          itemBuilder: (context, index) => switch (rows[index]) {
            final ListingGroup group => _GroupHeading(group),
            final ItemId id => _ListRow(
              key: ValueKey(id),
              id: id,
              density: density,
              showServer: scope == null && servers > 1,
            ),
            _ => const SizedBox.shrink(),
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 80)),
      ],
    );
  }
}

class _ListRow extends StatelessWidget {
  const new({
    required this.id,
    required this.density,
    required this.showServer,
    super.key,
  });

  final ItemId id;
  final Density density;
  final bool showServer;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Column(
      children: [
        ItemRow(id, density: density, showServer: showServer),
        Divider(height: 1, thickness: 1, color: colors.line),
      ],
    );
  }
}

class _GroupHeading extends ConsumerWidget {
  const new(this.group);

  final ListingGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final profile = group.server == null
        ? null
        : ref.watch(
            profilesProvider.select(
              (p) => p.firstWhereOrNull((p) => p.id == group.server),
            ),
          );
    final stats = group.server == null
        ? null
        : ref.watch(sessionProvider(group.server!).select((s) => s.stats));
    final formats = Formats.of(context);
    return Container(
      color: colors.raise,
      padding: const EdgeInsets.symmetric(horizontal: Spacing.phoneMargin),
      child: Row(
        spacing: 8,
        children: [
          if (profile != null)
            Monogram(profile)
          else
            Icon(
              group.label!.isEmpty
                  ? Symbols.label_off_rounded
                  : Symbols.sell_rounded,
              size: 18,
              color: colors.ink2,
            ),
          Text(
            profile?.name ??
                (group.label!.isEmpty ? strings.noLabel : group.label!),
            style: text.titleSmall,
          ),
          Text(
            '· ${group.count}',
            style: text.bodySmall!.copyWith(color: colors.muted),
          ),
          const Spacer(),
          if (stats != null)
            Text(
              '↓${formats.megabytes(stats.downloadRate)} · '
              '↑${formats.speed(stats.uploadRate)}',
              style: text.bodySmall!.copyWith(color: colors.muted),
            ),
        ],
      ),
    );
  }
}

class _EmptyList extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: .min,
            spacing: 12,
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: colors.sunk,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Symbols.inbox_rounded,
                  size: 44,
                  color: colors.ink2,
                ),
              ),
              Text(
                strings.emptyList,
                textAlign: .center,
                style: text.headlineSmall,
              ),
              Text(
                strings.emptyListBody,
                textAlign: .center,
                style: text.bodyMedium!.copyWith(color: colors.ink2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
