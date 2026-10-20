import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// A place in the app's navigation.
enum Destination {
  /// The dashboard.
  dashboard('/', Symbols.space_dashboard_rounded),

  /// The transfers of every server.
  transfers('/transfers', Symbols.swap_vert_rounded),

  /// Adding links and files.
  add('/add', Symbols.add_rounded),

  /// Speeds and statistics.
  stats('/stats', Symbols.monitoring_rounded),

  /// The servers; on a phone it is reached from the settings.
  servers('/servers', Symbols.dns_rounded),

  /// The settings.
  settings('/settings', Symbols.settings_rounded);

  new(this.path, this.icon);

  /// The route's path.
  final String path;

  /// The icon.
  final IconData icon;

  /// The name shown under the icon.
  ///
  /// [strings] the texts of the user's language.
  String label(AppLocalizations strings) => switch (this) {
    dashboard => strings.navDashboard,
    transfers => strings.navTransfers,
    add => strings.navAdd,
    stats => strings.navStats,
    servers => strings.navServers,
    settings => strings.navSettings,
  };

  /// The destination a location belongs to.
  ///
  /// [location] the current path.
  static Destination of(String location) {
    if (location.startsWith('/transfers') || location.startsWith('/server/')) {
      return transfers;
    }
    for (final destination in [add, stats, servers, settings]) {
      if (location.startsWith(destination.path)) return destination;
    }
    return dashboard;
  }
}

/// The frame around every page: the bottom bar on a phone, the rail on a
/// desktop.
class AppShell extends ConsumerWidget {
  /// Creates the frame.
  ///
  /// [location] the current path.
  /// [fullScreen] whether the page covers the navigation on a phone.
  /// [child] the page.
  const new({
    required this.location,
    required this.child,
    this.fullScreen = false,
    super.key,
  });

  /// The current path.
  final String location;

  /// Whether the page covers the navigation on a phone.
  final bool fullScreen;

  /// The page.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = AppLayout.of(context);
    final current = Destination.of(location);
    // Selected items bring their own action bar in place of the navigation.
    final selecting = ref.watch(selectionProvider.select((s) => s.isNotEmpty));
    if (layout == .phone) {
      return Scaffold(
        body: child,
        bottomNavigationBar: AnimatedSwitcher(
          duration: motion(context, Motion.sheetOut),
          transitionBuilder: (child, animation) => SizeTransition(
            sizeFactor: animation,
            alignment: Alignment.topCenter,
            child: child,
          ),
          child: fullScreen || selecting
              ? const SizedBox(width: double.infinity)
              : _BottomBar(current: current),
        ),
      );
    }
    final colors = PeercatColors.of(context);
    return Scaffold(
      body: Row(
        crossAxisAlignment: .stretch,
        children: [
          _Rail(current: current, labels: layout == .wide),
          VerticalDivider(width: 1, thickness: 1, color: colors.line),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _BottomBar extends ConsumerWidget {
  const new({required this.current});

  final Destination current;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PeercatColors.of(context);
    final attention = ref.watch(attentionProvider.select((a) => a.length));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 66,
          child: Row(
            children: [
              for (final destination in const [
                Destination.dashboard,
                Destination.transfers,
                Destination.add,
                Destination.stats,
                Destination.settings,
              ])
                Expanded(
                  child: _NavItem(
                    destination: destination,
                    selected: destination == current,
                    badge: destination == .dashboard ? attention : 0,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Rail extends ConsumerWidget {
  const new({required this.current, required this.labels});

  final Destination current;
  final bool labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PeercatColors.of(context);
    final attention = ref.watch(attentionProvider.select((a) => a.length));
    return ColoredBox(
      color: colors.surface,
      child: SizedBox(
        width: labels ? 76 : 60,
        child: Column(
          spacing: labels ? 6 : 10,
          children: [
            const SizedBox(height: 8),
            for (final destination in Destination.values)
              _NavItem(
                destination: destination,
                selected: destination == current,
                badge: destination == .dashboard ? attention : 0,
                showLabel: labels,
              ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const new({
    required this.destination,
    required this.selected,
    required this.badge,
    this.showLabel = true,
  });

  final Destination destination;
  final bool selected;
  final int badge;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final strings = AppLocalizations.of(context);
    final label = destination.label(strings);
    final add = destination == .add;
    final duration = motion(context, Motion.toggle);
    final pill = AnimatedContainer(
      duration: duration,
      curve: Easing.standard,
      // The rail without labels is 60 wide; a narrower pill keeps the badge
      // inside it.
      width: add || !showLabel ? 52 : 56,
      height: add ? 34 : 30,
      decoration: BoxDecoration(
        color: add
            ? colors.accent
            : selected
            ? colors.accentSoft
            : colors.surface.withValues(alpha: 0),
        borderRadius: BorderRadius.circular(add ? 12 : 15),
      ),
      alignment: Alignment.center,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: selected ? 1 : 0),
        duration: duration,
        builder: (context, fill, _) => Icon(
          destination.icon,
          size: add ? 26 : 22,
          fill: add ? 0 : fill,
          weight: add ? 600 : 450,
          color: add
              ? colors.onAccent
              : Color.lerp(colors.muted, colors.accentText, fill),
        ),
      ),
    );
    final icon = badge > 0
        // Anchored by its end, a wider count grows inwards, not past the
        // rail's edge.
        ? Stack(
            clipBehavior: .none,
            children: [
              pill,
              Positioned(
                top: -8,
                right: showLabel ? -3 : -1,
                child: Badge(label: Text('$badge')),
              ),
            ],
          )
        : pill;
    final item = Column(
      mainAxisSize: .min,
      mainAxisAlignment: .center,
      spacing: 4,
      children: [
        icon,
        if (showLabel)
          Text(
            label,
            maxLines: 1,
            overflow: .ellipsis,
            style: text.labelMedium!.copyWith(
              letterSpacing: 0,
              fontSize: 12,
              color: selected ? colors.ink : colors.muted,
              fontWeight: selected ? .w700 : const FontWeight(550),
            ),
          ),
      ],
    );
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: showLabel ? '' : label,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.tile),
          onTap: () => add
              ? context.push(destination.path)
              : context.go(destination.path),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            child: item,
          ),
        ),
      ),
    );
  }
}
