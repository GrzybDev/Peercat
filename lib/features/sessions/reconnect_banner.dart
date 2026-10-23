import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/address.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/sessions/ticking.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// A server that stopped answering, with the chain of its routes as they
/// are tried and the commands that wait for it; the rest of the screen
/// keeps the last data.
class ReconnectBanner extends ConsumerWidget {
  /// Creates the banner.
  ///
  /// [profile] the server.
  const new(this.profile, {super.key});

  /// The server.
  final ServerProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider(profile.id));
    final shown = session.phase == .retrying || session.queued.isNotEmpty;
    return MotionSize(
      duration: Motion.toggle,
      alignment: Alignment.topCenter,
      child: shown
          ? _Banner(profile: profile, session: session)
          : const SizedBox(width: double.infinity),
    );
  }
}

class _Banner extends ConsumerWidget {
  const new({required this.profile, required this.session});

  final ServerProfile profile;
  final SessionState session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final notifier = ref.read(sessionProvider(profile.id).notifier);
    final away = session.phase != .connected;
    final routes = _routes(profile);
    final trying = routes.indexWhere(
      (route) => session.routes[route.key] == RouteState.trying,
    );
    final failed = [
      for (final route in routes)
        if (session.routes[route.key] == RouteState.failed) route,
    ];
    final chained = routes.length > 1 && session.routes.isNotEmpty;
    final since = session.updatedAt == null
        ? '—'
        : formats.time(session.updatedAt!);
    final style = text.bodySmall!.copyWith(color: colors.badText);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: away ? colors.badSoft : colors.accentSoft,
        borderRadius: BorderRadius.circular(Radii.tile),
      ),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 10,
        children: [
          if (away)
            Row(
              spacing: 12,
              children: [
                Icon(Symbols.cloud_off_rounded, color: colors.badText),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(
                        chained && trying >= 0
                            ? strings.reconnectingRoute(
                                profile.name,
                                trying + 1,
                                routes.length,
                              )
                            : strings.serverUnreachable(profile.name),
                        style: text.titleSmall!.copyWith(color: colors.badText),
                      ),
                      if (chained && failed.isNotEmpty && trying >= 0)
                        Text(
                          strings.routesFailedNow(
                            _names(strings, failed),
                            failed.length,
                            routes[trying].name(strings),
                          ),
                          style: style,
                        )
                      else if (session.retryAt case final retryAt?)
                        Ticking.countdown(
                          until: retryAt,
                          builder: (context, now) => Text(
                            strings.retryingIn(
                              since,
                              retryAt.difference(now).inSeconds.clamp(0, 999),
                            ),
                            style: style,
                          ),
                        )
                      else
                        Text(strings.retryingIn(since, 0), style: style),
                    ],
                  ),
                ),
                if (!chained)
                  OutlinedButton(
                    onPressed: notifier.retryNow,
                    child: Text(strings.tryNow),
                  ),
              ],
            ),
          if (away && chained)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: .center,
              children: [
                for (final (index, route) in routes.indexed) ...[
                  if (index > 0)
                    Icon(
                      Symbols.chevron_right_rounded,
                      size: 16,
                      color: colors.badText,
                    ),
                  _RouteChip(route: route, state: session.routes[route.key]),
                ],
                // With the chain the title takes the width, and the button
                // follows the routes.
                TextButton(
                  onPressed: notifier.retryNow,
                  child: Text(strings.tryNow),
                ),
              ],
            ),
          for (final command in session.queued)
            Row(
              spacing: 10,
              children: [
                Icon(
                  Symbols.schedule_send_rounded,
                  size: 20,
                  color: away ? colors.badText : colors.accentText,
                ),
                Expanded(
                  child: Text(
                    strings.queuedCommand(
                      _describe(strings, command, session.items),
                    ),
                    style: text.bodySmall!.copyWith(
                      color: away ? colors.badText : colors.accentText,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => notifier.cancelQueued(command),
                  child: Text(strings.cancel),
                ),
              ],
            ),
        ],
      ),
    );
  }

  static List<_Route> _routes(ServerProfile profile) =>
      switch (profile.connection) {
        TransmissionConnection(:final addresses) => [
          for (final address in addresses)
            _Route(key: '$address', kind: routeOf(address)),
        ],
        _ => const [],
      };

  static String _names(AppLocalizations strings, List<_Route> routes) {
    final names = [for (final route in routes) route.name(strings)];
    return names.length < 2
        ? names.join()
        : '${names.take(names.length - 1).join(', ')} '
              '${strings.and} ${names.last}';
  }

  static String _describe(
    AppLocalizations strings,
    ClientCommand command,
    Map<String, DownloadItem> items,
  ) {
    String what(List<ItemId> ids) => ids.length == 1
        ? strings.quotedName(items[ids.single.nativeId]?.name ?? '')
        : strings.queuedItems(ids.length);
    return switch (command) {
      // Packages waiting for a start move to the downloads rather than resume.
      StartItems(:final ids)
          when ids.every(
            (id) => items[id.nativeId]?.state == ItemState.collected,
          ) =>
        strings.queuedStartCollected(what(ids)),
      StartItems(:final ids) => strings.queuedStart(what(ids)),
      StopItems(:final ids) => strings.queuedStop(what(ids)),
      RemoveItems(:final ids) => strings.queuedRemove(what(ids)),
      ItemsCommand(:final ids) => strings.queuedChange(what(ids)),
      _ => strings.queuedOther,
    };
  }
}

class _Route {
  const new({required this.key, required this.kind});

  final String key;
  final AddressRoute kind;

  String name(AppLocalizations strings) => switch (kind) {
    .lan => strings.routeLan,
    .vpn => strings.routeVpn,
    .internet => strings.routeInternet,
  };
}

class _RouteChip extends StatelessWidget {
  const new({required this.route, required this.state});

  final _Route route;
  final RouteState? state;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final trying = state == RouteState.trying;
    final failed = state == RouteState.failed;
    final color = trying ? colors.onAccent : colors.badText;
    return AnimatedContainer(
      duration: motion(context, Motion.toggle),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: trying ? colors.accent : colors.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(Radii.chip),
      ),
      child: Row(
        mainAxisSize: .min,
        spacing: 6,
        children: [
          Icon(
            switch (route.kind) {
              .lan => Symbols.lan_rounded,
              .vpn => Symbols.vpn_lock_rounded,
              .internet => Symbols.public_rounded,
            },
            size: 16,
            color: failed ? color.withValues(alpha: 0.6) : color,
          ),
          Text(
            route.name(strings),
            style: Theme.of(context).textTheme.labelMedium!.copyWith(
              color: failed ? color.withValues(alpha: 0.6) : color,
              fontWeight: .w700,
              decoration: failed ? TextDecoration.lineThrough : null,
              decorationColor: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// The servers whose banners the screens show above their lists.
///
/// [sessions] every server with its state.
List<ServerProfile> bannerServers(
  List<(ServerProfile, SessionState)> sessions,
) => [
  for (final (profile, session) in sessions)
    if (session.phase == .retrying || session.queued.isNotEmpty) profile,
];
