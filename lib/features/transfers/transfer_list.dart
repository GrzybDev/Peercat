import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/item.dart';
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
    return CustomScrollView(
      slivers: [
        SliverFixedExtentList.builder(
          itemCount: rows.length,
          itemExtent: rowExtent(density) + 1,
          itemBuilder: (context, index) => _ListRow(
            key: ValueKey(rows[index]),
            id: rows[index],
            density: density,
            showServer: scope == null && servers > 1,
          ),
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
