import 'package:animations/animations.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/shell.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/clients/lan_search.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/add/add_page.dart';
import 'package:peercat/features/attention/attention_page.dart';
import 'package:peercat/features/attention/captcha_page.dart';
import 'package:peercat/features/dashboard/dashboard_page.dart';
import 'package:peercat/features/servers/lan_search_page.dart';
import 'package:peercat/features/servers/server_settings_page.dart';
import 'package:peercat/features/servers/server_wizard.dart';
import 'package:peercat/features/servers/servers_page.dart';
import 'package:peercat/features/settings/settings_page.dart';
import 'package:peercat/features/stats/stats_page.dart';
import 'package:peercat/features/transfers/transfers_page.dart';
import 'package:peercat/features/tray/compact_page.dart';

/// Creates the app's routes.
///
/// [initial] the path the app opens on.
GoRouter createRouter({String initial = '/'}) => GoRouter(
  initialLocation: initial,
  routes: [
    ShellRoute(
      builder: (context, state, child) => AppShell(
        location: state.uri.path,
        fullScreen: _fullScreen.any(state.uri.path.startsWith),
        child: child,
      ),
      routes: [
        _top('/', (_) => const DashboardPage()),
        _top('/transfers', (_) => const TransfersPage()),
        _top('/tray', (_) => const CompactTrayPage()),
        GoRoute(
          path: '/add',
          // A task of its own: it rises over the screen it was opened from.
          pageBuilder: (context, state) => CustomTransitionPage(
            key: state.pageKey,
            child: switch (state.extra) {
              final AddIntake intake => AddPage(intake: intake),
              final String text => AddPage(text: text),
              _ => const AddPage(),
            },
            transitionDuration: motion(context, Motion.sheetIn),
            reverseTransitionDuration: motion(context, Motion.sheetOut),
            transitionsBuilder: (context, animation, secondary, child) =>
                SharedAxisTransition(
                  animation: animation,
                  secondaryAnimation: secondary,
                  transitionType: .vertical,
                  fillColor: PeercatColors.of(context).bg,
                  child: child,
                ),
          ),
        ),
        _drill(
          '/server/:id',
          (state) => ServerPage(id: state.pathParameters['id']!),
        ),
        _drill('/attention', (_) => const AttentionPage()),
        _drill(
          '/captcha/:server/:id',
          (state) => CaptchaPage(
            id: ItemId(
              state.pathParameters['server']!,
              state.pathParameters['id']!,
            ),
          ),
        ),
        _top(
          '/stats',
          (_) => const StatsPage(),
          routes: [
            _drill('servers', (_) => const ServerStatsPage()),
            _drill(
              'servers/:id',
              (state) => ServerStatsPage(serverId: state.pathParameters['id']),
            ),
          ],
        ),
        _top(
          '/settings',
          (_) => const SettingsPage(),
          routes: [
            _drill(
              ':section',
              (state) => SettingsPage(
                section: SettingsSection.values
                    .asNameMap()[state.pathParameters['section']],
              ),
            ),
          ],
        ),
        _top(
          '/servers',
          (_) => const ServersPage(),
          routes: [
            _drill(
              'new',
              (state) => ServerWizard(found: state.extra as FoundServer?),
            ),
            _drill('search', (_) => const LanSearchPage()),
            _drill(
              ':id/edit',
              (state) => ServerWizard(editing: state.pathParameters['id']),
            ),
            _drill(
              ':id/settings',
              (state) => ServerSettingsPage(id: state.pathParameters['id']!),
            ),
            _drill(
              ':id/settings/:part',
              (state) => ServerSettingsPage(
                id: state.pathParameters['id']!,
                part: SettingsPart.values
                    .asNameMap()[state.pathParameters['part']],
              ),
            ),
          ],
        ),
      ],
    ),
  ],
);

// Pages that cover the bottom bar on a phone, as a task of their own.
const _fullScreen = ['/servers/', '/add', '/captcha/', '/tray'];

/// A top destination; switching between them fades through.
GoRoute _top(
  String path,
  Widget Function(GoRouterState state) page, {
  List<RouteBase> routes = const [],
}) => GoRoute(
  path: path,
  routes: routes,
  pageBuilder: (context, state) => CustomTransitionPage(
    key: state.pageKey,
    child: page(state),
    transitionDuration: motion(context, Motion.sheetIn),
    reverseTransitionDuration: motion(context, Motion.sheetOut),
    transitionsBuilder: (context, animation, secondary, child) =>
        FadeThroughTransition(
          animation: animation,
          secondaryAnimation: secondary,
          fillColor: PeercatColors.of(context).bg,
          child: child,
        ),
  ),
);

/// A page deeper in a destination; it slides along the shared axis.
GoRoute _drill(String path, Widget Function(GoRouterState state) page) =>
    GoRoute(
      path: path,
      pageBuilder: (context, state) => CustomTransitionPage(
        key: state.pageKey,
        child: page(state),
        transitionDuration: motion(context, Motion.sheetIn),
        reverseTransitionDuration: motion(context, Motion.sheetOut),
        transitionsBuilder: (context, animation, secondary, child) =>
            SharedAxisTransition(
              animation: animation,
              secondaryAnimation: secondary,
              transitionType: .horizontal,
              fillColor: PeercatColors.of(context).bg,
              child: child,
            ),
      ),
    );
