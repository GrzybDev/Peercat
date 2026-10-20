import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/add/add_targets.dart';
import 'package:peercat/l10n/app_localizations.dart';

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

class _Note extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final color = colors.ink2;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.sunk,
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
