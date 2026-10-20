import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/filter_sheet.dart';
import 'package:peercat/features/transfers/transfer_list.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The transfers of every server in one list.
class TransfersPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final listing = ref.watch(listingProvider(null));
    final totals = ref.watch(totalsProvider);
    final subtitle = [
      strings.itemCount(listing.total),
      '↓${formats.speed(totals.downloadRate)}',
      '↑${formats.speed(totals.uploadRate)}',
    ].join(' · ');
    return _TransfersFrame(
      scope: null,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Column(
          crossAxisAlignment: .start,
          children: [
            Text(strings.navTransfers),
            Text(
              subtitle,
              style: text.bodySmall!.copyWith(color: colors.muted),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: strings.sortAndView,
            onPressed: () => unawaited(showSortSheet(context)),
            icon: const Icon(Symbols.sort_rounded),
          ),
        ],
      ),
    );
  }
}

/// The list under its bar.
class _TransfersFrame extends StatelessWidget {
  const new({required this.scope, required this.appBar});

  final String? scope;
  final PreferredSizeWidget appBar;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Scaffold(
      appBar: appBar,
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          Divider(height: 1, thickness: 1, color: colors.line),
          Expanded(child: TransferList(scope: scope)),
        ],
      ),
    );
  }
}
