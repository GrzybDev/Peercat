import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/turtle_icon.dart';
import 'package:peercat/clients/http/address.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/dashboard/speed_figure.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/servers/servers_page.dart';
import 'package:peercat/features/sessions/password_prompt.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/stats/limits_sheet.dart';
import 'package:peercat/features/stats/speed_chart.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// A server's card: its state, speeds, a small chart and the facts that
/// matter at a glance; a tap opens the server's list, or the password
/// dialog of a server that waits for its password.
class ServerCard extends ConsumerWidget {
  /// Creates the card.
  ///
  /// [profile] the server.
  /// [compact] whether to leave out the chart and the switch, as in a
  /// narrow desktop column.
  const new(this.profile, {this.compact = false, super.key});

  /// The server.
  final ServerProfile profile;

  /// Whether to leave out the chart and the switch.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final (phase, info) = ref.watch(
      sessionProvider(profile.id).select((s) => (s.phase, s.info)),
    );
    final waiting = phase == .needsPassword;
    final program = info == null
        ? programName(strings, profile.connection.kind)
        : programVersion(strings, info);
    final pill = SessionPill(phase: phase);
    final duration = motion(context, Motion.toggle);
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.serverCard),
        side: BorderSide(color: colors.line),
      ),
      clipBehavior: .antiAlias,
      child: InkWell(
        onTap: waiting
            ? () => unawaited(askPassword(context, profile))
            : () => context.go('/server/${profile.id}'),
        // On a phone the cards share a fixed height, which large text can
        // outgrow.
        child: SingleChildScrollView(
          primary: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: Column(
              crossAxisAlignment: .stretch,
              mainAxisSize: .min,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    Monogram(profile, size: compact ? 28 : 38),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .start,
                        children: [
                          // The state stays beside the name while both fit,
                          // and moves under it in a narrow card.
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: .center,
                            children: [
                              Text(
                                profile.name,
                                maxLines: 1,
                                overflow: .ellipsis,
                                style: text.titleMedium,
                              ),
                              if (waiting) pill,
                            ],
                          ),
                          Text(
                            waiting
                                ? [
                                    program,
                                    ?connectionAddress(profile.connection),
                                  ].join(' · ')
                                : program,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: text.bodySmall!.copyWith(
                              color: colors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!waiting) pill,
                  ],
                ),
                MotionSize(
                  duration: duration,
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: duration,
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.topCenter,
                      children: [...previous, ?current],
                    ),
                    child: waiting
                        ? Padding(
                            key: const ValueKey('password'),
                            padding: const EdgeInsets.only(top: 12, bottom: 6),
                            child: PasswordPrompt(profile),
                          )
                        : _Figures(
                            profile,
                            compact: compact,
                            key: const ValueKey('figures'),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The speeds, chart, facts and slow mode switch of a server's card.
class _Figures extends ConsumerWidget {
  const new(this.profile, {required this.compact, super.key});

  final ServerProfile profile;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final session = ref.watch(sessionProvider(profile.id));
    final info = session.info;
    final stats = session.stats;
    final active = session.items.values.where(isActive).length;
    final (routeIcon, routeName) = _route(strings, info?.route);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: 10),
        GestureDetector(
          onTap: () =>
              unawaited(showLimitsSheet(context, serverId: profile.id)),
          child: Wrap(
            spacing: 14,
            children: [
              SpeedFigure(
                rate: stats.downloadRate,
                direction: .down,
                style: text.displaySmall!.copyWith(fontSize: 26),
              ),
              SpeedFigure(
                rate: stats.uploadRate,
                direction: .up,
                style: text.displaySmall!.copyWith(fontSize: 26),
              ),
            ],
          ),
        ),
        if (!compact)
          SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SpeedChart(
                histories: [ref.watch(speedHistoryProvider(profile.id))],
                labels: false,
              ),
            ),
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _Fact(
                label: strings.route,
                icon: routeIcon,
                value: routeName,
              ),
            ),
            Expanded(
              child: _Fact(
                label: strings.sectionActive,
                value: strings.activeOf(active, session.items.length),
              ),
            ),
            Expanded(
              child: _Fact(
                label: strings.free,
                value: stats.freeBytes == null
                    ? '—'
                    : formats.bytes(stats.freeBytes!),
              ),
            ),
          ],
        ),
        if (!compact &&
            info?.capabilities.contains(Capability.alternativeSpeed) == true)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            secondary: TurtleIcon(color: colors.ink2),
            title: Text(strings.turtleMode, style: text.bodyMedium),
            value: stats.alternativeSpeed ?? false,
            onChanged: (enabled) => unawaited(
              ref
                  .read(sessionProvider(profile.id).notifier)
                  .execute(SetAlternativeSpeed(enabled: enabled)),
            ),
          ),
      ],
    );
  }

  static (IconData?, String) _route(AppLocalizations strings, String? route) {
    if (route == null) return (null, '—');
    if (route.contains(myJDownloaderServer.host)) {
      return (Symbols.hub_rounded, 'My.JD');
    }
    final uri = Uri.tryParse(route);
    if (uri == null || uri.host.isEmpty) return (null, '—');
    return switch (routeOf(uri)) {
      .lan => (Symbols.lan_rounded, strings.routeLan),
      .vpn => (Symbols.vpn_lock_rounded, strings.routeVpn),
      .internet => (Symbols.public_rounded, uri.scheme.toUpperCase()),
    };
  }
}

class _Fact extends StatelessWidget {
  const new({required this.label, required this.value, this.icon});

  final String label;
  final String value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: .start,
      spacing: 2,
      children: [
        Text(label, style: text.bodySmall!.copyWith(color: colors.muted)),
        Row(
          spacing: 4,
          children: [
            if (icon case final icon?) Icon(icon, size: 16, color: colors.ink2),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: .ellipsis,
                style: text.bodyMedium!.copyWith(fontWeight: .w700),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
