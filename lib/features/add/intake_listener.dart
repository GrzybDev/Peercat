import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/features/add/add_input.dart';
import 'package:peercat/features/add/add_page.dart';
import 'package:peercat/features/add/add_review.dart';
import 'package:peercat/features/add/add_targets.dart';
import 'package:peercat/features/intake/intake_provider.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Opens groups from the system or a drop: asks for the server when several
/// take a group and none is set for its kind, then reviews the groups or,
/// when the settings say so, adds them right away.
///
/// [ref] the reference of a mounted widget.
/// [groups] the groups.
/// [server] the server already chosen, if any.
Future<void> openIntake(
  WidgetRef ref,
  List<AddGroup> groups, {
  String? server,
}) async {
  if (groups.isEmpty) return;
  final router = ref.read(routerProvider);
  var chosen = server;
  if (groups case [final group] when chosen == null) {
    final targets = ref.read(addTargetsProvider(neededFor(group)));
    final preset = ref.read(settingsProvider).defaultServers[group.kind];
    if (targets.length > 1 && !targets.any((t) => t.id == preset)) {
      final context = router.routerDelegate.navigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      chosen = await chooseTarget(context, group);
      if (chosen == null || !ref.context.mounted) return;
    }
  }
  var left = groups;
  if (ref.read(settingsProvider).addRightAway) {
    final sender = AddSender(ref);
    left = [
      for (final group in groups)
        if (!await sender.sendWithDefaults(group, server: chosen)) group,
    ];
    final added = groups.length - left.length;
    final context = router.routerDelegate.navigatorKey.currentContext;
    if (added > 0 && context != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).addedCount(added))),
      );
    }
  }
  if (left.isEmpty || !ref.context.mounted) return;
  unawaited(
    router.push(
      '/add',
      extra: AddIntake(groups: left, server: chosen),
    ),
  );
}

/// Opens what the system hands over in the add flow.
class IntakeListener extends ConsumerStatefulWidget {
  /// Creates the listener.
  ///
  /// [child] the app below.
  const new({required this.child, super.key});

  /// The app below.
  final Widget child;

  @override
  ConsumerState<IntakeListener> createState() => _IntakeListenerState();
}

class _IntakeListenerState extends ConsumerState<IntakeListener> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(intakeProvider, (_, items) {
      if (items.isEmpty) return;
      // Launch arguments arrive before the router has built a page.
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_open()));
    }, fireImmediately: true);
  }

  Future<void> _open() async {
    final items = ref.read(intakeProvider.notifier).take();
    if (items.isEmpty) return;
    final disabled = ref.read(settingsProvider).disabledIntake;
    final groups = [
      for (final group in await groupsOfIntake(items))
        if (!disabled.contains(group.kind)) group,
    ];
    if (mounted) await openIntake(ref, groups);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
