import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/clients/http/address.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/data/secret_store.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/servers/server_transfer_view.dart';
import 'package:peercat/features/sessions/password_prompt.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The servers with their state and the addresses tried in order; they are
/// reordered by dragging.
class ServersPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final profiles = ref.watch(profilesProvider);
    final totals = ref.watch(totalsProvider);
    final phone = AppLayout.of(context) == .phone;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: phone && context.canPop()
            ? IconButton(
                tooltip: strings.back,
                onPressed: context.pop,
                icon: const Icon(Symbols.arrow_back_rounded),
              )
            : null,
        actions: [
          if (canTransfer(profiles))
            IconButton(
              tooltip: strings.transferServers,
              onPressed: () => unawaited(showServerTransfer(context, ref)),
              icon: const Icon(Symbols.qr_code_2_rounded),
            ),
          const SizedBox(width: 4),
        ],
        title: Column(
          crossAxisAlignment: .start,
          children: [
            Text(strings.navServers),
            Text(
              '${strings.serverCount(totals.servers)} · '
              '${strings.connectedOf(totals.connected, totals.servers)}',
              style: text.bodySmall!.copyWith(color: colors.muted),
            ),
          ],
        ),
      ),
      body: _Centered(
        child: ReorderableListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          buildDefaultDragHandles: false,
          itemCount: profiles.length,
          onReorderItem: (from, to) =>
              ref.read(profilesProvider.notifier).move(from, to),
          itemBuilder: (context, index) => Padding(
            key: ValueKey(profiles[index].id),
            padding: const EdgeInsets.only(bottom: Spacing.cardGap),
            child: ReorderableDelayedDragStartListener(
              index: index,
              child: _ServerCard(profiles[index]),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: _Centered(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => context.go('/servers/new'),
                icon: const Icon(Symbols.add_rounded),
                label: Text(strings.addServer),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps a column readable in a wide window.
class _Centered extends StatelessWidget {
  const new({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: child,
    ),
  );
}

class _ServerCard extends ConsumerWidget {
  const new(this.profile);

  final ServerProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final session = ref.watch(
      sessionProvider(profile.id).select((s) => (s.phase, s.info)),
    );
    final (phase, info) = session;
    final waiting = phase == .needsPassword;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(Radii.serverCard),
        border: Border.all(color: colors.line),
        boxShadow: colors.cardShadow,
      ),
      child: Material(
        type: .transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.serverCard),
          onTap: waiting
              ? () => unawaited(askPassword(context, profile))
              : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 6, 10),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    Monogram(profile, size: 38),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .start,
                        spacing: 2,
                        children: [
                          Row(
                            spacing: 8,
                            children: [
                              Flexible(
                                child: Text(
                                  profile.name,
                                  overflow: .ellipsis,
                                  style: text.titleMedium,
                                ),
                              ),
                              SessionPill(phase: phase),
                            ],
                          ),
                          Text(
                            info == null
                                ? programName(strings, profile.connection.kind)
                                : programVersion(strings, info),
                            style: text.bodySmall!.copyWith(
                              color: colors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _Menu(profile),
                  ],
                ),
                const SizedBox(height: 10),
                for (final (index, route) in _routes(
                  profile,
                  info?.route,
                ).indexed)
                  _RouteRow(
                    number: index + 1,
                    route: route,
                    inUse: info?.route != null && route.matches(info!.route!),
                  ),
                if (_pinned(profile) case final pinned?)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 2),
                    child: Row(
                      spacing: 6,
                      children: [
                        Icon(
                          Symbols.verified_user_rounded,
                          size: 16,
                          color: colors.muted,
                        ),
                        Text(
                          strings.pinnedCertificate(
                            fingerprintPairs(pinned.substring(0, 8)),
                          ),
                          style: text.bodySmall!.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                MotionSize(
                  duration: Motion.toggle,
                  alignment: Alignment.topCenter,
                  child: waiting
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(0, 4, 8, 4),
                          child: PasswordPrompt(profile),
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String? _pinned(ServerProfile profile) => switch (profile.connection) {
    TransmissionConnection(:final pinnedCertificate) ||
    JDownloaderLocalConnection(:final pinnedCertificate) => pinnedCertificate,
    _ => null,
  };

  static List<_Route> _routes(ServerProfile profile, String? current) =>
      switch (profile.connection) {
        TransmissionConnection(:final addresses) => [
          for (final address in addresses)
            _Route(
              label: '${address.host}:${address.port}',
              kind: routeOf(address),
              key: '$address',
            ),
        ],
        JDownloaderLocalConnection(:final address) => [
          _Route(
            label: '${address.host}:${address.port}',
            kind: routeOf(address),
            key: '$address',
          ),
        ],
        MyJDownloaderConnection(:final preferDirect) => [
          if (preferDirect)
            const _Route(label: '', kind: .lan, key: 'direct', direct: true),
          _Route(
            label: myJDownloaderServer.host,
            kind: .internet,
            key: myJDownloaderServer.host,
            relay: true,
          ),
        ],
        // Sample servers show the invented address they pretend to use.
        DemoConnection() => [
          if (Uri.tryParse(current ?? '') case final Uri uri?
              when uri.host.isNotEmpty)
            _Route(
              label: '${uri.host}:${uri.port}',
              kind: routeOf(uri),
              key: '$uri',
            ),
        ],
      };
}

class _Route {
  const new({
    required this.label,
    required this.kind,
    required this.key,
    this.direct = false,
    this.relay = false,
  });

  final String label;
  final AddressRoute kind;
  final String key;
  final bool direct;
  final bool relay;

  // A direct JDownloader route is any address but the relay's.
  bool matches(String route) =>
      direct ? !route.contains(myJDownloaderServer.host) : route.contains(key);
}

class _RouteRow extends StatelessWidget {
  const new({required this.number, required this.route, required this.inUse});

  final int number;
  final _Route route;
  final bool inUse;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final kind = route.relay
        ? strings.routeRelay
        : route.direct
        ? strings.routeDirect
        : switch (route.kind) {
            .lan => strings.routeLan,
            .vpn => strings.routeVpn,
            .internet => strings.routeInternet,
          };
    return Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 8),
      child: Row(
        spacing: 10,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: inUse ? colors.accent : colors.sunk,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '$number',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: inUse ? colors.onAccent : colors.ink2,
              ),
            ),
          ),
          Icon(
            route.relay
                ? Symbols.hub_rounded
                : switch (route.kind) {
                    .lan => Symbols.lan_rounded,
                    .vpn => Symbols.vpn_lock_rounded,
                    .internet => Symbols.public_rounded,
                  },
            size: 20,
            color: colors.ink2,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                if (route.label.isNotEmpty)
                  Text(
                    route.label,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: PeercatTypography.mono.copyWith(color: colors.ink),
                  ),
                Text(
                  number > 1 && !inUse
                      ? '$kind · ${strings.addressBackup}'
                      : kind,
                  style: text.bodySmall!.copyWith(color: colors.muted),
                ),
              ],
            ),
          ),
          if (inUse)
            StatusPill(
              strings.addressInUse,
              icon: Symbols.check_rounded,
              iconColor: colors.good,
            ),
        ],
      ),
    );
  }
}

/// A server's connection state as a small pill with an icon.
class SessionPill extends StatelessWidget {
  /// Creates the pill.
  ///
  /// [phase] where the connection stands.
  const new({required this.phase, super.key});

  /// Where the connection stands.
  final SessionPhase phase;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    return switch (phase) {
      .connected => StatusPill(
        strings.statusConnected,
        icon: Symbols.check_circle_rounded,
        iconColor: colors.good,
      ),
      .connecting => StatusPill(
        strings.statusConnecting,
        icon: Symbols.progress_activity_rounded,
      ),
      .retrying => StatusPill(
        strings.statusRetrying,
        icon: Symbols.cloud_off_rounded,
        tone: .error,
      ),
      .needsPassword => StatusPill(
        strings.statusNeedsPassword,
        icon: Symbols.lock_rounded,
        tone: .attention,
      ),
      .unauthorized => StatusPill(
        strings.statusUnauthorized,
        icon: Symbols.lock_rounded,
        tone: .error,
      ),
      .needsSignIn => StatusPill(
        strings.statusNeedsSignIn,
        icon: Symbols.login_rounded,
        tone: .attention,
      ),
      .untrusted => StatusPill(
        strings.statusUntrusted,
        icon: Symbols.gpp_maybe_rounded,
        tone: .attention,
      ),
    };
  }
}

enum _Action { test, settings, edit, remove }

class _Menu extends ConsumerWidget {
  const new(this.profile);

  final ServerProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    return PopupMenuButton<_Action>(
      tooltip: strings.more,
      icon: const Icon(Symbols.more_vert_rounded),
      onSelected: (action) => switch (action) {
        .test => ref.read(sessionProvider(profile.id).notifier).retryNow(),
        .settings => context.go('/servers/${profile.id}/settings'),
        .edit => context.go('/servers/${profile.id}/edit'),
        .remove => unawaited(_remove(context, ref)),
      },
      itemBuilder: (context) => [
        PopupMenuItem(value: .test, child: Text(strings.serverTest)),
        if (ref.watch(
          sessionProvider(profile.id).select(
            (s) =>
                s.info?.capabilities.contains(Capability.serverSettings) ??
                false,
          ),
        ))
          PopupMenuItem(value: .settings, child: Text(strings.serverSettings)),
        if (profile.connection is! DemoConnection)
          PopupMenuItem(value: .edit, child: Text(strings.serverEdit)),
        PopupMenuItem(value: .remove, child: Text(strings.serverRemove)),
      ],
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.removeServerTitle(profile.name)),
        content: Text(strings.removeServerBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.bad,
              foregroundColor: colors.onBad,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.serverRemove),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    ref.read(profilesProvider.notifier).remove(profile.id);
    await ref.read(secretStoreProvider).forget(profile.id);
  }
}
