import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/desktop_controller.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/add/add_targets.dart';
import 'package:peercat/features/settings/path_mapping_settings.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/associations.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';

/// Whether Peercat runs on Windows or Linux, which have the desktop settings.
bool get desktopSystem => switch (defaultTargetPlatform) {
  .windows || .linux => true,
  _ => false,
};

/// How often the servers are asked, in front and hidden.
class RefreshSettings extends ConsumerWidget {
  /// Creates the part.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Overline(strings.refreshOnScreen),
        ChoiceTiles<Duration>(
          selected: settings.refresh,
          onSelected: (refresh) =>
              notifier.update((s) => s.copyWith(refresh: refresh)),
          choices: [
            Choice(
              value: const Duration(seconds: 2),
              icon: Symbols.bolt_rounded,
              title: strings.durationSeconds(2),
              subtitle: strings.refreshFreshest,
            ),
            Choice(
              value: const Duration(seconds: 5),
              icon: Symbols.speed_rounded,
              title: strings.durationSeconds(5),
              subtitle: strings.refreshRecommended,
            ),
            Choice(
              value: const Duration(seconds: 10),
              icon: Symbols.timer_rounded,
              title: strings.durationSeconds(10),
              subtitle: strings.refreshThrifty,
            ),
            Choice(
              value: const Duration(seconds: 30),
              icon: Symbols.hourglass_rounded,
              title: strings.durationSeconds(30),
            ),
          ],
        ),
        if (desktopSystem) ...[
          Overline(strings.refreshHidden),
          ChoiceTiles<HiddenRefresh>(
            selected: settings.hiddenRefresh,
            onSelected: (refresh) =>
                notifier.update((s) => s.copyWith(hiddenRefresh: refresh)),
            choices: [
              Choice(
                value: .seconds20,
                icon: Symbols.timer_rounded,
                title: strings.durationSeconds(20),
              ),
              Choice(
                value: .minute,
                icon: Symbols.hourglass_rounded,
                title: strings.durationMinutes(1),
              ),
              Choice(
                value: .paused,
                icon: Symbols.pause_circle_rounded,
                title: strings.refreshPause,
                subtitle: strings.refreshPauseHint,
              ),
            ],
          ),
        ],
        if (defaultTargetPlatform == .android) ...[
          Overline(strings.refreshBackground),
          ChoiceTiles<BackgroundPeriod>(
            selected: settings.backgroundChecks,
            onSelected: (period) =>
                notifier.update((s) => s.copyWith(backgroundChecks: period)),
            choices: [
              Choice(
                value: .off,
                icon: Symbols.notifications_off_rounded,
                title: strings.checksOff,
              ),
              Choice(
                value: .quarterHour,
                icon: Symbols.schedule_rounded,
                title: strings.checksQuarterHour,
                subtitle: strings.checksQuarterHourHint,
              ),
              Choice(
                value: .hour,
                icon: Symbols.nights_stay_rounded,
                title: strings.checksHourly,
              ),
            ],
          ),
          const SizedBox(height: 12),
          GroupCard(
            children: [
              SwitchListTile(
                secondary: const Icon(Symbols.monitor_heart_rounded),
                title: Text(strings.liveMode),
                subtitle: Text(strings.liveModeHint),
                value: settings.liveMode,
                onChanged: (value) =>
                    notifier.update((s) => s.copyWith(liveMode: value)),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        _Note(strings.refreshNote),
      ],
    );
  }
}

/// Whether adding asks, where things go, and the default servers.
class AddingSettings extends ConsumerWidget {
  /// Creates the part.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: 12),
        GroupCard(
          children: [
            SwitchListTile(
              secondary: const Icon(Symbols.bolt_rounded),
              title: Text(strings.addRightAway),
              subtitle: Text(strings.addRightAwayHint),
              value: settings.addRightAway,
              onChanged: (value) =>
                  notifier.update((s) => s.copyWith(addRightAway: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.play_circle_rounded),
              title: Text(strings.startRightAway),
              subtitle: Text(strings.startRightAwaySetting),
              value: settings.startRightAway,
              onChanged: (value) =>
                  notifier.update((s) => s.copyWith(startRightAway: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.content_paste_search_rounded),
              title: Text(strings.suggestClipboard),
              subtitle: Text(
                AppLayout.of(context).isDesktop
                    ? strings.suggestClipboardHintDesktop
                    : strings.suggestClipboardHintPhone,
              ),
              value: settings.suggestClipboard,
              onChanged: (value) =>
                  notifier.update((s) => s.copyWith(suggestClipboard: value)),
            ),
          ],
        ),
        Overline(strings.defaultServer),
        GroupCard(
          children: [
            _DefaultServer(
              title: strings.defaultTorrents,
              hint: strings.defaultTorrentsHint,
              needs: Capability.addMagnet,
              kinds: const {IntakeKind.magnet, IntakeKind.torrent},
            ),
            _DefaultServer(
              title: strings.defaultLinks,
              hint: strings.defaultLinksHint,
              needs: Capability.addLinks,
              kinds: const {
                IntakeKind.container,
                IntakeKind.nzb,
                IntakeKind.metalink,
              },
            ),
          ],
        ),
        Overline(strings.targetFolder),
        ChoiceTiles<DestinationChoice>(
          selected: settings.destination,
          onSelected: (choice) =>
              notifier.update((s) => s.copyWith(destination: choice)),
          choices: [
            Choice(
              value: .lastUsed,
              icon: Symbols.history_rounded,
              title: strings.folderLastUsed,
              subtitle: strings.folderLastUsedHint,
            ),
            Choice(
              value: .serverDefault,
              icon: Symbols.folder_rounded,
              title: strings.folderServerDefault,
              subtitle: strings.folderServerDefaultHint,
            ),
          ],
        ),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            ListTile(
              leading: const Icon(Symbols.link_rounded),
              title: Text(strings.settingsAssociations),
              subtitle: Text(strings.associationsHint),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: () => context.go('/settings/associations'),
            ),
          ],
        ),
      ],
    );
  }
}

/// The default server of some kinds: "ask" or one of the servers that take
/// them; with one such server there is nothing to choose.
class _DefaultServer extends ConsumerWidget {
  const new({
    required this.title,
    required this.hint,
    required this.needs,
    required this.kinds,
  });

  final String title;
  final String hint;
  final Capability needs;
  final Set<IntakeKind> kinds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          Text(title, style: text.titleSmall),
          Text(hint, style: text.bodySmall!.copyWith(color: colors.ink2)),
          ServerChoice(needs: needs, kinds: kinds),
        ],
      ),
    );
  }
}

/// Chips that pick the default server of some kinds, with "ask" first.
class ServerChoice extends ConsumerWidget {
  /// Creates the chips.
  ///
  /// [needs] what a server needs to take the kinds.
  /// [kinds] the kinds the choice applies to.
  const new({required this.needs, required this.kinds, super.key});

  /// What a server needs to take the kinds.
  final Capability needs;

  /// The kinds the choice applies to.
  final Set<IntakeKind> kinds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final targets = ref.watch(addTargetsProvider(needs));
    final chosen = ref.watch(
      settingsProvider.select(
        (s) => {for (final kind in kinds) s.defaultServers[kind]},
      ),
    );
    if (targets.isEmpty) {
      return Text(
        strings.noServerForKind,
        style: text.bodySmall!.copyWith(color: colors.muted),
      );
    }
    if (targets case [final only]) {
      return Row(
        spacing: 6,
        children: [
          Monogram(only),
          Text(only.name, style: text.labelLarge),
          Text(
            '· ${strings.onlyServer}',
            style: text.bodySmall!.copyWith(color: colors.muted),
          ),
        ],
      );
    }
    final selected = chosen.length == 1 ? chosen.single : null;
    void choose(ServerProfile? server) => ref
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            defaultServers: {
              for (final MapEntry(:key, :value) in s.defaultServers.entries)
                if (!kinds.contains(key)) key: value,
              if (server != null)
                for (final kind in kinds) kind: server.id,
            },
          ),
        );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceChip(
          label: Text(strings.ask),
          selected: selected == null,
          onSelected: (_) => choose(null),
        ),
        for (final target in targets)
          ChoiceChip(
            avatar: Monogram(target),
            label: Text(target.name),
            selected: selected == target.id,
            onSelected: (_) => choose(target),
          ),
      ],
    );
  }
}

/// Which kinds of links and files Peercat opens from the system, where each
/// goes, and whether Peercat is their default app.
class AssociationsSettings extends ConsumerStatefulWidget {
  /// Creates the part.
  const new({super.key});

  @override
  ConsumerState<AssociationsSettings> createState() =>
      _AssociationsSettingsState();
}

class _AssociationsSettingsState extends ConsumerState<AssociationsSettings>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from the system's default apps page, the choices are read again.
  int _generation = 0;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == .resumed) setState(() => _generation++);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final associations = ref.watch(associationsProvider);
    return Column(
      crossAxisAlignment: .stretch,
      spacing: Spacing.cardGap,
      children: [
        const SizedBox(height: 4),
        _Note(switch (defaultTargetPlatform) {
          _ when associations == null => strings.associationsPhoneNote,
          .linux => strings.associationsLinuxNote,
          _ => strings.associationsWindowsNote,
        }, accent: true),
        for (final kind in IntakeKind.values)
          _KindCard(
            kind: kind,
            associations: associations,
            generation: _generation,
          ),
        if (associations case final associations?
            when associations.hasSystemPage)
          _SystemPageLink(associations: associations),
        Overline(strings.afterOpening),
        for (final (icon, title, body) in [
          (
            Symbols.input_rounded,
            strings.openRecognise,
            strings.openRecogniseHint,
          ),
          (
            Symbols.alt_route_rounded,
            strings.openChoose,
            strings.openChooseHint,
          ),
          (
            Symbols.error_rounded,
            strings.openNoServer,
            strings.openNoServerHint,
          ),
        ])
          GroupCard(
            children: [
              ListTile(
                leading: Icon(icon),
                title: Text(title),
                subtitle: Text(body),
              ),
            ],
          ),
      ],
    );
  }
}

class _KindCard extends ConsumerWidget {
  const new({
    required this.kind,
    required this.associations,
    required this.generation,
  });

  final IntakeKind kind;
  final Associations? associations;
  final int generation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final enabled = ref.watch(
      settingsProvider.select((s) => !s.disabledIntake.contains(kind)),
    );
    final (icon, title, patterns, needs) = switch (kind) {
      .magnet => (
        Symbols.link_rounded,
        strings.kindMagnet,
        'magnet:?xt=urn:btih:…',
        Capability.addMagnet,
      ),
      .torrent => (
        Symbols.description_rounded,
        strings.kindTorrentFile,
        '.torrent',
        Capability.addTorrentFile,
      ),
      .container => (
        Symbols.inventory_2_rounded,
        strings.kindContainers,
        '.dlc .ccf .rsdf .sfdl .sft .crawljob',
        Capability.addContainers,
      ),
      .nzb => (
        Symbols.newspaper_rounded,
        strings.kindNzb,
        '.nzb',
        Capability.addContainers,
      ),
      .metalink => (
        Symbols.dataset_linked_rounded,
        strings.kindMetalink,
        '.metalink .meta4',
        Capability.addContainers,
      ),
    };
    final associations = this.associations;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: enabled ? 1 : 0.6,
      child: GroupCard(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 10,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.sunk,
                        borderRadius: BorderRadius.circular(Radii.field),
                      ),
                      child: SizedBox.square(dimension: 40, child: Icon(icon)),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .start,
                        children: [
                          Text(title, style: text.titleSmall),
                          Text(
                            patterns,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: PeercatTypography.mono.copyWith(
                              fontSize: 12,
                              color: colors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: enabled,
                      onChanged: (value) => ref
                          .read(settingsProvider.notifier)
                          .update(
                            (s) => s.copyWith(
                              disabledIntake: value
                                  ? s.disabledIntake.difference({kind})
                                  : {...s.disabledIntake, kind},
                            ),
                          ),
                    ),
                  ],
                ),
                if (enabled) ServerChoice(needs: needs, kinds: {kind}),
                if (associations != null && enabled)
                  _DefaultApp(
                    associations: associations,
                    targets: kind.targets,
                    generation: generation,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether the system opens a kind with Peercat, with a way to make it so.
class _DefaultApp extends StatefulWidget {
  const new({
    required this.associations,
    required this.targets,
    required this.generation,
  });

  final Associations associations;
  final List<String> targets;
  final int generation;

  @override
  State<_DefaultApp> createState() => _DefaultAppState();
}

class _DefaultAppState extends State<_DefaultApp> {
  late Future<DefaultApp> _chosen = _read();

  Future<DefaultApp> _read() =>
      widget.associations.defaultFor(widget.targets.first);

  @override
  void didUpdateWidget(_DefaultApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.generation != widget.generation) _chosen = _read();
  }

  Future<void> _makeDefault() async {
    await widget.associations.makeDefault(widget.targets);
    if (mounted) {
      setState(() {
        _chosen = _read();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return FutureBuilder(
      future: _chosen,
      builder: (context, snapshot) {
        final chosen = snapshot.data;
        if (chosen == null) return const SizedBox(height: 36);
        return Row(
          spacing: 8,
          children: [
            Icon(
              chosen.peercat
                  ? Symbols.check_circle_rounded
                  : Symbols.error_rounded,
              fill: 1,
              size: 18,
              color: chosen.peercat ? colors.good : colors.attn,
            ),
            Expanded(
              child: Text(
                chosen.peercat
                    ? strings.defaultAppYes
                    : chosen.other == null
                    ? strings.defaultAppNone
                    : strings.defaultAppOther(chosen.other!),
                style: text.bodySmall!.copyWith(color: colors.ink2),
              ),
            ),
            if (!chosen.peercat)
              OutlinedButton.icon(
                onPressed: () => unawaited(_makeDefault()),
                icon: Icon(
                  widget.associations.setsDefaultItself
                      ? Symbols.check_rounded
                      : Symbols.open_in_new_rounded,
                ),
                label: Text(strings.associationsSetDefault),
              ),
          ],
        );
      },
    );
  }
}

/// A link to the desktop's own page of file associations.
class _SystemPageLink extends StatelessWidget {
  const new({required this.associations});

  final Associations associations;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return GroupCard(
      children: [
        ListTile(
          leading: const Icon(Symbols.settings_applications_rounded),
          title: Text(strings.kdeFileAssociations),
          trailing: const Icon(Symbols.open_in_new_rounded),
          onTap: () => unawaited(associations.openSystemSettings()),
        ),
      ],
    );
  }
}

/// Starting with the system, what closing the window does and where this
/// computer finds the servers' folders.
class ComputerSettings extends ConsumerStatefulWidget {
  /// Creates the part.
  const new({super.key});

  @override
  ConsumerState<ComputerSettings> createState() => _ComputerSettingsState();
}

class _ComputerSettingsState extends ConsumerState<ComputerSettings> {
  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final autostart = ref.watch(autostartProvider);
    final desktop = ref.watch(desktopServicesProvider);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final held = ref.watch(showShortcutHeldProvider);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        if (autostart != null) ...[
          Overline(strings.startingUp),
          GroupCard(
            children: [
              SwitchListTile(
                secondary: const Icon(Symbols.power_settings_new_rounded),
                title: Text(strings.autostartTitle),
                subtitle: Text(
                  defaultTargetPlatform == .windows
                      ? strings.autostartWindows
                      : strings.autostartLinux,
                ),
                value: autostart.isEnabled,
                onChanged: (enabled) =>
                    setState(() => autostart.setEnabled(enabled: enabled)),
              ),
              SwitchListTile(
                secondary: const Icon(Symbols.move_to_inbox_rounded),
                title: Text(strings.startHidden),
                subtitle: Text(strings.startHiddenHint),
                value: settings.startHidden,
                onChanged: (value) =>
                    notifier.update((s) => s.copyWith(startHidden: value)),
              ),
            ],
          ),
        ],
        Overline(strings.afterClosing),
        CloseChoice(
          selected: settings.closeAction,
          onSelected: (action) =>
              notifier.update((s) => s.copyWith(closeAction: action)),
        ),
        if (desktop?.trayHost?.available case final available?)
          ValueListenableBuilder(
            valueListenable: available,
            builder: (context, shown, _) => MotionSize(
              duration: Motion.toggle,
              alignment: Alignment.topCenter,
              child: shown
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: _Note(strings.noTrayNote, accent: true),
                    ),
            ),
          ),
        Overline(strings.trayGroup),
        GroupCard(
          children: [
            SwitchListTile(
              secondary: const Icon(Symbols.select_window_rounded),
              title: Text(strings.trayAlways),
              subtitle: Text(strings.trayAlwaysHint),
              value: settings.trayAlways,
              onChanged: (value) =>
                  notifier.update((s) => s.copyWith(trayAlways: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.speed_rounded),
              title: Text(strings.tooltipSpeeds),
              subtitle: Text(strings.tooltipSpeedsHint),
              value: settings.tooltipSpeeds,
              onChanged: (value) =>
                  notifier.update((s) => s.copyWith(tooltipSpeeds: value)),
            ),
          ],
        ),
        if (desktop?.shortcut.isSupported ?? false) ...[
          Overline(strings.globalShortcut),
          GroupCard(
            children: [
              ListTile(
                leading: const Icon(Symbols.keyboard_rounded),
                title: Text(strings.showOrHideWindow),
                subtitle: settings.showShortcut.isEmpty
                    ? Text(strings.shortcutOff)
                    : held
                    ? null
                    : Text(
                        strings.shortcutTaken,
                        style: TextStyle(color: colors.badText),
                      ),
                trailing: Row(
                  mainAxisSize: .min,
                  spacing: 10,
                  children: [
                    if (settings.showShortcut.isNotEmpty)
                      KeyCap(settings.showShortcut),
                    OutlinedButton(
                      onPressed: () => unawaited(_changeShortcut()),
                      child: Text(strings.change),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
        const PathMappingSettings(),
      ],
    );
  }

  Future<void> _changeShortcut() async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (_) => const _ShortcutDialog(),
    );
    if (chosen == null) return;
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(showShortcut: chosen));
  }
}

/// Records a key combination: a modifier with a letter, a digit or a
/// function key.
class _ShortcutDialog extends StatefulWidget {
  const new();

  @override
  State<_ShortcutDialog> createState() => _ShortcutDialogState();
}

class _ShortcutDialogState extends State<_ShortcutDialog> {
  String? _chosen;

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return .handled;
    final keys = HardwareKeyboard.instance;
    final label = event.logicalKey.keyLabel.toUpperCase();
    final usable = RegExp(r'^([A-Z0-9]|F([1-9]|1[0-2]))$').hasMatch(label);
    final modified =
        keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed;
    if (usable && modified) {
      setState(
        () => _chosen = [
          if (keys.isControlPressed) 'Ctrl',
          if (keys.isAltPressed) 'Alt',
          if (keys.isShiftPressed) 'Shift',
          if (keys.isMetaPressed) 'Super',
          label,
        ].join('+'),
      );
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final chosen = _chosen;
    return AlertDialog(
      title: Text(strings.shortcutPress),
      content: Focus(
        autofocus: true,
        onKeyEvent: _key,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 320, minHeight: 72),
          child: Column(
            mainAxisSize: .min,
            spacing: 12,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 150),
                child: chosen == null
                    ? Text(
                        '…',
                        key: const ValueKey(''),
                        style: text.headlineSmall,
                      )
                    : KeyCap(chosen, key: ValueKey(chosen)),
              ),
              Text(strings.shortcutHint, style: text.bodySmall),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: Text(strings.shortcutTurnOff),
        ),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: chosen == null
              ? null
              : () => Navigator.pop(context, chosen),
          child: Text(strings.save),
        ),
      ],
    );
  }
}

/// The three ways closing the window can go, as tiles; the dialog shown on
/// the first close leaves out "ask".
class CloseChoice extends StatelessWidget {
  /// Creates the tiles.
  ///
  /// [selected] the chosen way.
  /// [onSelected] called with a tapped way.
  /// [ask] whether asking each time is offered.
  const new({
    required this.selected,
    required this.onSelected,
    this.ask = true,
    super.key,
  });

  /// The chosen way.
  final CloseAction? selected;

  /// Called with a tapped way.
  final ValueChanged<CloseAction> onSelected;

  /// Whether asking each time is offered.
  final bool ask;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return ChoiceTiles<CloseAction>(
      selected: selected,
      onSelected: onSelected,
      choices: [
        if (ask)
          Choice(
            value: .ask,
            icon: Symbols.help_rounded,
            title: strings.closeAsk,
            subtitle: strings.closeAskHint,
          ),
        Choice(
          value: .minimize,
          icon: Symbols.move_to_inbox_rounded,
          title: strings.closeMinimize,
          subtitle: strings.closeMinimizeHint,
        ),
        Choice(
          value: .quit,
          icon: Symbols.power_settings_new_rounded,
          title: strings.closeQuit,
          subtitle: strings.closeQuitHint,
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const new(this.text, {this.accent = false});

  final String text;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final color = accent ? colors.accentText : colors.ink2;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: accent ? colors.accentSoft : colors.sunk,
        borderRadius: BorderRadius.circular(Radii.tile),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          spacing: 10,
          crossAxisAlignment: .start,
          children: [
            Icon(Symbols.info_rounded, size: 20, color: color),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall!
                    .copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
