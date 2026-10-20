import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/turtle_icon.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/l10n/app_localizations.dart';

const _megabyte = 1000000;

/// Shows the sheet with the slow mode and the global limits of one server or
/// all of them.
///
/// [context] a context under the app's navigator.
/// [serverId] the server to start with, or null for all.
Future<void> showLimitsSheet(BuildContext context, {String? serverId}) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _LimitsSheet(serverId: serverId),
    );

class _LimitsSheet extends ConsumerStatefulWidget {
  const new({required this.serverId});

  final String? serverId;

  @override
  ConsumerState<_LimitsSheet> createState() => _LimitsSheetState();
}

class _LimitsSheetState extends ConsumerState<_LimitsSheet> {
  late String? _scope = widget.serverId;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final sessions = [
      for (final (profile, session) in ref.watch(allSessionsProvider))
        if (session.info?.capabilities.contains(Capability.globalSpeedLimits) ??
            false)
          (profile, session),
    ];
    final scoped = [
      for (final entry in sessions)
        if (_scope == null || entry.$1.id == _scope) entry,
    ];
    final slow = [
      for (final (profile, session) in scoped)
        if (session.stats.alternativeSpeed != null) (profile, session),
    ];
    final slowOn =
        slow.isNotEmpty && slow.every((s) => s.$2.stats.alternativeSpeed!);
    // Only torrent servers upload, and only they have a slow mode.
    final uploads = scoped.where(
      (s) => s.$2.info!.capabilities.contains(Capability.alternativeSpeed),
    );
    void each(
      ClientCommand Function(ServerStats stats) command,
      Iterable<(ServerProfile, SessionState)> targets,
    ) {
      for (final (profile, session) in targets) {
        unawaited(
          ref
              .read(sessionProvider(profile.id).notifier)
              .execute(command(session.stats)),
        );
      }
    }

    int? common(int? Function(ServerStats stats) limit) {
      final values = {for (final (_, s) in scoped) limit(s.stats)};
      return values.length == 1 ? values.single : -1;
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(strings.speedLimits, style: text.headlineSmall),
                ),
                IconButton(
                  tooltip: strings.close,
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Symbols.close_rounded),
                ),
              ],
            ),
            if (sessions.length > 1)
              SingleChildScrollView(
                scrollDirection: .horizontal,
                child: Row(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text(strings.allServersShort),
                      selected: _scope == null,
                      onSelected: (_) => setState(() => _scope = null),
                    ),
                    for (final (profile, _) in sessions)
                      ChoiceChip(
                        avatar: Monogram(profile),
                        label: Text(profile.name),
                        selected: _scope == profile.id,
                        onSelected: (_) => setState(() => _scope = profile.id),
                      ),
                  ],
                ),
              ),
            if (slow.isNotEmpty)
              _SlowModeCard(
                on: slowOn,
                limits: slow.length == 1 ? slow.single.$2.stats : null,
                onChanged: (on) =>
                    each((_) => SetAlternativeSpeed(enabled: on), slow),
              ),
            if (slowOn) _Note(strings.slowModeOverrides),
            _LimitChoice(
              icon: Symbols.arrow_circle_down_rounded,
              iconColor: PeercatColors.of(context).down,
              title: strings.downloadLimitTitle,
              values: const [5, 10, 25, 50],
              current: common((s) => s.normalDownloadLimit),
              onChanged: (limit) => each(
                (stats) => SetGlobalSpeedLimits(
                  downloadBytesPerSecond: limit,
                  uploadBytesPerSecond: stats.normalUploadLimit,
                ),
                scoped,
              ),
            ),
            if (uploads.isNotEmpty)
              _LimitChoice(
                icon: Symbols.arrow_circle_up_rounded,
                iconColor: PeercatColors.of(context).up,
                title: strings.uploadLimitTitle,
                values: const [1, 2.5, 5, 10],
                current: common((s) => s.normalUploadLimit),
                onChanged: (limit) => each(
                  (stats) => SetGlobalSpeedLimits(
                    downloadBytesPerSecond: stats.normalDownloadLimit,
                    uploadBytesPerSecond: limit,
                  ),
                  uploads,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SlowModeCard extends StatelessWidget {
  const new({required this.on, required this.limits, required this.onChanged});

  final bool on;
  final ServerStats? limits;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final formats = Formats.of(context);
    final limits = this.limits;
    return Material(
      color: on ? colors.accentSoft : colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.tile),
        side: BorderSide(color: on ? colors.accent : colors.line),
      ),
      child: SwitchListTile(
        secondary: const TurtleIcon(),
        title: Text(strings.turtleMode),
        subtitle: on && limits != null
            ? Text(
                [
                  if (limits.downloadLimit case final down?)
                    '↓${formats.speed(down)}',
                  if (limits.uploadLimit case final up?)
                    '↑${formats.speed(up)}',
                ].join(' · '),
              )
            : Text(strings.slowModeHint),
        value: on,
        onChanged: onChanged,
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(Radii.tile),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          spacing: 10,
          crossAxisAlignment: .start,
          children: [
            Icon(Symbols.info_rounded, size: 20, color: colors.accentText),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall!
                    .copyWith(color: colors.accentText),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Quick values for one limit, in megabytes per second, with no limit first
/// and a custom value last.
class _LimitChoice extends StatelessWidget {
  const new({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.values,
    required this.current,
    required this.onChanged,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final List<double> values;

  /// The limit all servers share, null for none, -1 when they differ.
  final int? current;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final formats = Formats.of(context);
    final quick = [for (final value in values) (value * _megabyte).round()];
    final number = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toString(),
    );
    final current = this.current;
    final custom = current != null && current > 0 && !quick.contains(current);
    return Column(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        Row(
          spacing: 8,
          children: [
            Icon(icon, color: iconColor, fill: 1),
            Text(title, style: text.titleSmall),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: Text(strings.noLimit),
              selected: current == null,
              onSelected: (_) => onChanged(null),
            ),
            for (final (index, limit) in quick.indexed)
              ChoiceChip(
                label: Text(
                  index == quick.length - 1
                      ? '${number.format(values[index])} '
                            '${strings.megabytesPerSecond}'
                      : number.format(values[index]),
                ),
                selected: current == limit,
                onSelected: (_) => onChanged(limit),
              ),
            ChoiceChip(
              label: Text(
                custom ? formats.speed(current) : strings.customLimit,
              ),
              selected: custom,
              onSelected: (_) async {
                final limit = await _askLimit(context, title);
                if (limit != null) onChanged(limit);
              },
            ),
          ],
        ),
      ],
    );
  }

  static Future<int?> _askLimit(BuildContext context, String title) {
    final controller = TextEditingController();
    final strings = AppLocalizations.of(context);
    int? parse() {
      final value = double.tryParse(controller.text.replaceAll(',', '.'));
      return value == null || value <= 0 ? null : (value * _megabyte).round();
    }

    return showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
          ],
          decoration: InputDecoration(suffixText: strings.megabytesPerSecond),
          onSubmitted: (_) => Navigator.pop(context, parse()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, parse()),
            child: Text(strings.save),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }
}

/// Whether the slow mode is on for some of the servers: how many have it,
/// of those that have one.
final slowModeProvider = Provider<(int on, int of)>((ref) {
  var on = 0;
  var of = 0;
  for (final (_, session) in ref.watch(allSessionsProvider)) {
    if (session.stats.alternativeSpeed case final slow?) {
      of++;
      if (slow) on++;
    }
  }
  return (on, of);
});
