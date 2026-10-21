import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/entering.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/clients/lan_search.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The search of the local network; tests replace it.
final lanSearchProvider = Provider<LanSearch>((ref) => LanSearch());

/// Looks for servers in the local network and starts the wizard with the
/// one chosen.
class LanSearchPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<LanSearchPage> createState() => _LanSearchPageState();
}

class _LanSearchPageState extends ConsumerState<LanSearchPage> {
  Map<String, List<String>>? _networks;
  final _found = <FoundServer>[];
  var _done = 0;
  var _running = false;
  StreamSubscription<FoundServer>? _search;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    unawaited(_search?.cancel());
    super.dispose();
  }

  Future<void> _start() async {
    final search = ref.read(lanSearchProvider);
    setState(() {
      _found.clear();
      _done = 0;
      _running = true;
    });
    final networks = await search.networks();
    if (!mounted) return;
    setState(() => _networks = networks);
    _search = search
        .search(
          [for (final hosts in networks.values) ...hosts],
          onProgress: (done) {
            if (mounted) setState(() => _done = done);
          },
        )
        .listen(
          (server) => setState(() => _found.add(server)),
          onDone: () {
            if (mounted) setState(() => _running = false);
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final networks = _networks;
    final total = networks?.values.fold(0, (sum, hosts) => sum + hosts.length);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.back,
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/servers/new'),
          icon: const Icon(Symbols.arrow_back_rounded),
        ),
        title: Text(strings.lanSearch),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              _Status(
                running: _running,
                networks: networks?.keys.toList(),
                progress: total == null || total == 0 ? null : _done / total,
                found: _found.length,
                onAgain: _running ? null : () => unawaited(_start()),
              ),
              if (_found.isNotEmpty)
                GroupCard(
                  children: [
                    for (final server in _found)
                      Entering(
                        key: ValueKey(server.address),
                        child: _FoundTile(server),
                      ),
                  ],
                ),
              if (!_running &&
                  _found.isEmpty &&
                  (networks?.isNotEmpty ?? false))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    strings.lanSearchEmptyHint,
                    style: Theme.of(context).textTheme.bodyMedium!
                        .copyWith(color: PeercatColors.of(context).ink2),
                  ),
                ),
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => context.go('/servers/new'),
                  icon: const Icon(Symbols.edit_rounded),
                  label: Text(strings.addByAddress),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const new({
    required this.running,
    required this.networks,
    required this.progress,
    required this.found,
    required this.onAgain,
  });

  final bool running;
  final List<String>? networks;
  final double? progress;
  final int found;
  final VoidCallback? onAgain;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final networks = this.networks;
    final none = networks != null && networks.isEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: Spacing.cardGap),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(
        color: colors.sunk,
        borderRadius: BorderRadius.circular(Radii.group),
      ),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 12,
            children: [
              Icon(Symbols.wifi_find_rounded, color: colors.accentText),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      none
                          ? strings.lanNoNetwork
                          : running
                          ? strings.lanSearching
                          : strings.lanSearchFound(found),
                      style: text.titleSmall!.copyWith(color: colors.ink),
                    ),
                    if (networks != null && networks.isNotEmpty)
                      Text(
                        strings.lanSearchWhere(networks.join(', ')),
                        style: text.bodySmall!.copyWith(color: colors.muted),
                      ),
                  ],
                ),
              ),
              if (!running && !none)
                TextButton(
                  onPressed: onAgain,
                  child: Text(strings.lanSearchAgain),
                ),
            ],
          ),
          MotionSize(
            duration: Motion.rowCollapse,
            alignment: Alignment.topCenter,
            child: running
                ? LinearProgressIndicator(
                    value: progress,
                    borderRadius: BorderRadius.circular(2),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _FoundTile extends ConsumerWidget {
  const new(this.server);

  final FoundServer server;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final address = server.address;
    final added = ref
        .watch(profilesProvider)
        .firstWhereOrNull(
          (profile) => switch (profile.connection) {
            TransmissionConnection(:final addresses) => addresses.any(
              (known) => _sameHost(known, address),
            ),
            JDownloaderLocalConnection(address: final known) => _sameHost(
              known,
              address,
            ),
            _ => false,
          },
        );
    final transmission = server.kind == .transmission;
    return ListTile(
      leading: Icon(
        transmission ? Symbols.hub_rounded : Symbols.cloud_download_rounded,
        color: colors.accentText,
      ),
      title: Text(
        transmission ? strings.programTransmission : strings.programJdownloader,
      ),
      subtitle: Text(
        [
          '${address.host}:${address.port}',
          if (!transmission) strings.foundLocalApi,
          if (added != null)
            strings.foundAdded(added.name)
          else if (server.refusesThisDevice)
            strings.foundRefuses
          else if (server.needsPassword)
            strings.foundNeedsPassword,
        ].join(' · '),
      ),
      trailing: added == null
          ? const Icon(Symbols.chevron_right_rounded)
          : null,
      enabled: added == null,
      onTap: () => context.go('/servers/new', extra: server),
    );
  }

  static bool _sameHost(Uri a, Uri b) => a.host == b.host && a.port == b.port;
}
