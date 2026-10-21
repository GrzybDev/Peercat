import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/dialog_controllers.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/number_stepper.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/app/widgets/turtle_icon.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server_settings.dart';
import 'package:peercat/features/servers/server_settings_page.dart';
import 'package:peercat/features/servers/server_settings_provider.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The current values of a daemon's part, for its row in the list.
///
/// [context] a context under the app's localisations.
/// [part] the part.
/// [settings] the daemon's settings.
String partSummary(
  BuildContext context,
  SettingsPart part,
  DaemonSettings settings,
) {
  final strings = AppLocalizations.of(context);
  final formats = Formats.of(context);
  final o = settings.options;
  String limit(int? value, {required bool? limited}) =>
      limited ?? false ? formats.speed(value ?? 0) : strings.noLimitValue;
  String days(Set<int> days) => _dayRanges(strings, days);
  String count(int? size, {required bool? enabled}) =>
      enabled ?? false ? '${size ?? 0}' : strings.noLimitValue;
  final parts = switch (part) {
    .downloading => [
      ?o.downloadDir,
      if (o.incompleteDirEnabled ?? false)
        strings.incompleteIn(_baseName(o.incompleteDir ?? '')),
      if (o.renamePartialFiles ?? false) strings.partFiles,
    ],
    .speed => [
      '↓ ${limit(o.downloadLimit, limited: o.downloadLimited)}',
      '↑ ${limit(o.uploadLimit, limited: o.uploadLimited)}',
      if (o.slowSchedule ?? false)
        strings.scheduleSummary(
          formats.timeOfDay(o.slowFrom ?? .zero),
          formats.timeOfDay(o.slowUntil ?? .zero),
          days(o.slowDays ?? const {}),
        ),
    ],
    .queue => [
      strings.queueDownloadsSummary(
        count(o.downloadQueueSize, enabled: o.downloadQueueEnabled),
      ),
      strings.queueSeedsSummary(
        count(o.seedQueueSize, enabled: o.seedQueueEnabled),
      ),
      if (o.stalledQueueEnabled ?? false)
        strings.stalledSummary(formats.duration(o.stalledAfter ?? .zero)),
    ],
    .seeding => [
      if (o.ratioLimited ?? false)
        strings.ratioSummary(formats.ratio(o.ratioLimit ?? 0))
      else
        strings.ratioUnlimited,
      if (o.idleLimited ?? false)
        strings.idleSummary(formats.duration(o.idleLimit ?? .zero)),
    ],
    .network => [
      strings.portSummary(o.peerPort ?? 0),
      _encryptionSummary(strings, o.encryption),
    ],
    .blocklist => [
      if (o.blocklistEnabled ?? false) ...[
        strings.blocklistOn,
        strings.blocklistEntries(
          settings.blocklistSize,
          formats.count(settings.blocklistSize),
        ),
      ] else
        strings.blocklistOff,
    ],
    .scripts => [
      strings.scriptDoneSummary(
        o.doneScriptEnabled ?? false
            ? _baseName(o.doneScript ?? '')
            : strings.none,
      ),
      if (o.addedScriptEnabled != null)
        strings.scriptAddedSummary(
          o.addedScriptEnabled ?? false
              ? _baseName(o.addedScript ?? '')
              : strings.none,
        ),
    ],
    .trackers => [
      strings.defaultTrackersSummary(_trackerCount(o.defaultTrackers ?? '')),
    ],
    .info => [
      'Transmission ${settings.version}',
      'RPC ${settings.rpcVersion}',
      if (settings.jsonRpc) 'JSON-RPC 2.0',
    ],
    .general || .accounts => const <String>[],
  };
  return parts.join(' · ');
}

/// The settings of one part of a Transmission daemon.
class DaemonPart extends ConsumerWidget {
  /// Creates the part.
  ///
  /// [id] the server profile's id.
  /// [settings] the daemon's settings.
  /// [part] the part.
  const new({
    required this.id,
    required this.settings,
    required this.part,
    super.key,
  });

  /// The server profile's id.
  final String id;

  /// The daemon's settings.
  final DaemonSettings settings;

  /// The part.
  final SettingsPart part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void set(DaemonOptions options) =>
        applySettings(context, ref, id, SetDaemonOptions(options));
    return switch (part) {
      .downloading => _Downloading(id: id, settings: settings, set: set),
      .speed => _Speed(settings: settings, set: set),
      .queue => _Queue(settings: settings, set: set),
      .seeding => _Seeding(settings: settings, set: set),
      .network => _Network(id: id, settings: settings, set: set),
      .blocklist => _Blocklist(id: id, settings: settings, set: set),
      .scripts => _Scripts(settings: settings, set: set),
      .trackers => _Trackers(settings: settings, set: set),
      .info || .general || .accounts => _Info(settings: settings),
    };
  }
}

typedef _Set = void Function(DaemonOptions options);

/// The default folder with its free space, unfinished files, starting and
/// the disk cache.
class _Downloading extends ConsumerWidget {
  const new({required this.id, required this.settings, required this.set});

  final String id;
  final DaemonSettings settings;
  final _Set set;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final formats = Formats.of(context);
    final o = settings.options;
    final free = ref.watch(
      sessionProvider(id).select((state) => state.stats.freeBytes),
    );
    final incomplete = o.incompleteDirEnabled ?? false;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Overline(strings.defaultFolder),
        PathField(
          path: o.downloadDir ?? '',
          trailing: free == null
              ? null
              : Text(
                  strings.freeSpace(formats.bytes(free)),
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: colors.goodText, fontWeight: .w700),
                ),
          onChanged: (path) => set(DaemonOptions(downloadDir: path)),
          title: strings.defaultFolder,
          absolute: true,
        ),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            Column(
              crossAxisAlignment: .stretch,
              children: [
                SwitchListTile(
                  secondary: const Icon(Symbols.folder_special_rounded),
                  title: Text(strings.incompleteFolder),
                  subtitle: Text(strings.incompleteFolderHint),
                  value: incomplete,
                  onChanged: (value) =>
                      set(DaemonOptions(incompleteDirEnabled: value)),
                ),
                MotionSize(
                  duration: Motion.toggle,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Opacity(
                      opacity: incomplete ? 1 : 0.5,
                      child: PathField(
                        path: o.incompleteDir ?? '',
                        onChanged: (path) =>
                            set(DaemonOptions(incompleteDir: path)),
                        title: strings.incompleteFolder,
                        absolute: true,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.extension_rounded),
              title: Text(strings.partExtension),
              subtitle: Text(strings.partExtensionHint),
              value: o.renamePartialFiles ?? false,
              onChanged: (value) =>
                  set(DaemonOptions(renamePartialFiles: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.play_circle_rounded),
              title: Text(strings.startAdded),
              subtitle: Text(strings.startAddedHint),
              value: o.startAddedTorrents ?? false,
              onChanged: (value) =>
                  set(DaemonOptions(startAddedTorrents: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.delete_sweep_rounded),
              title: Text(strings.trashTorrents),
              subtitle: Text(strings.trashTorrentsHint),
              value: o.trashOriginalTorrentFiles ?? false,
              onChanged: (value) =>
                  set(DaemonOptions(trashOriginalTorrentFiles: value)),
            ),
            if (o.cacheSizeMegabytes case final cache?)
              StepperRow(
                icon: Symbols.memory_rounded,
                title: strings.diskCache,
                subtitle: strings.diskCacheHint,
                stepper: NumberStepper(
                  value: cache,
                  format: (value) => '$value MB',
                  step: 4,
                  min: 4,
                  max: 1024,
                  onChanged: (value) =>
                      set(DaemonOptions(cacheSizeMegabytes: value.toInt())),
                ),
              ),
          ],
        ),
        SettingsNote(strings.defaultFolderNote),
      ],
    );
  }
}

/// The limits, the slow mode with its own limits and its schedule over the
/// week.
class _Speed extends ConsumerWidget {
  const new({required this.settings, required this.set});

  final DaemonSettings settings;
  final _Set set;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final formats = Formats.of(context);
    final text = Theme.of(context).textTheme;
    final o = settings.options;
    final slow = o.slowMode ?? false;
    final scheduled = o.slowSchedule ?? false;
    final from = o.slowFrom ?? .zero;
    final until = o.slowUntil ?? .zero;
    final days = o.slowDays ?? const <int>{};
    final now = ref.read(clockProvider)();
    final next = scheduled ? nextSlowStart(now, from, days) : null;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            SpeedLimitRow(
              icon: Icon(Symbols.arrow_circle_down_rounded, color: colors.down),
              title: strings.downloadLimit,
              limited: o.downloadLimited ?? false,
              limit: o.downloadLimit ?? 0,
              onLimited: (value) => set(DaemonOptions(downloadLimited: value)),
              onLimit: (value) => set(DaemonOptions(downloadLimit: value)),
            ),
            SpeedLimitRow(
              icon: Icon(Symbols.arrow_circle_up_rounded, color: colors.up),
              title: strings.uploadLimit,
              limited: o.uploadLimited ?? false,
              limit: o.uploadLimit ?? 0,
              onLimited: (value) => set(DaemonOptions(uploadLimited: value)),
              onLimit: (value) => set(DaemonOptions(uploadLimit: value)),
            ),
          ],
        ),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          children: [
            Column(
              crossAxisAlignment: .stretch,
              spacing: 12,
              children: [
                Row(
                  spacing: 14,
                  children: [
                    AnimatedContainer(
                      duration: motion(context, Motion.toggle),
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: slow ? colors.accent : colors.sunk,
                        borderRadius: BorderRadius.circular(Radii.button),
                      ),
                      child: Center(
                        child: TurtleIcon(
                          color: slow ? colors.onAccent : colors.ink,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .start,
                        children: [
                          Text(strings.turtleMode, style: text.titleMedium),
                          Text(
                            [
                              if (slow)
                                strings.slowModeOn
                              else
                                strings.slowModeOff,
                              if (next != null)
                                _nextText(strings, formats, now, next),
                            ].join(' · '),
                            style: text.bodySmall!.copyWith(
                              color: colors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: slow,
                      onChanged: (value) => set(DaemonOptions(slowMode: value)),
                    ),
                  ],
                ),
                Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: _SpeedField(
                        direction: Symbols.arrow_downward_rounded,
                        value: o.slowDownloadLimit ?? 0,
                        title: strings.slowDownloadLimit,
                        onChanged: (value) =>
                            set(DaemonOptions(slowDownloadLimit: value)),
                      ),
                    ),
                    Expanded(
                      child: _SpeedField(
                        direction: Symbols.arrow_upward_rounded,
                        value: o.slowUploadLimit ?? 0,
                        title: strings.slowUploadLimit,
                        onChanged: (value) =>
                            set(DaemonOptions(slowUploadLimit: value)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            Column(
              crossAxisAlignment: .stretch,
              children: [
                SwitchListTile(
                  title: Text(strings.slowSchedule),
                  subtitle: Text(
                    strings.slowScheduleRange(
                      formats.timeOfDay(from),
                      formats.timeOfDay(until),
                    ),
                  ),
                  value: scheduled,
                  onChanged: (value) => set(DaemonOptions(slowSchedule: value)),
                ),
                AnimatedOpacity(
                  duration: motion(context, Motion.toggle),
                  opacity: scheduled ? 1 : 0.5,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Column(
                      crossAxisAlignment: .stretch,
                      spacing: 12,
                      children: [
                        _TimeRange(
                          from: from,
                          until: until,
                          onFrom: (time) => set(DaemonOptions(slowFrom: time)),
                          onUntil: (time) =>
                              set(DaemonOptions(slowUntil: time)),
                        ),
                        _DayButtons(
                          days: days,
                          onChanged: (days) =>
                              set(DaemonOptions(slowDays: days)),
                        ),
                        Text(
                          strings.weekPreview(
                            '${_dayName(strings, now.weekday)} '
                            '${formats.timeOfDay(_sinceMidnight(now))}',
                          ),
                          style: text.bodySmall!.copyWith(
                            color: colors.muted,
                            fontWeight: .w600,
                          ),
                        ),
                        _WeekPreview(
                          from: from,
                          until: until,
                          days: days,
                          now: now,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  static String _nextText(
    AppLocalizations strings,
    Formats formats,
    DateTime now,
    DateTime next,
  ) {
    final time = formats.timeOfDay(_sinceMidnight(next));
    // UTC dates, as a local day with a clock change is not 24 hours long.
    final today = DateTime.utc(now.year, now.month, now.day);
    final day = DateTime.utc(next.year, next.month, next.day);
    return switch (day.difference(today).inDays) {
      0 => strings.slowNextToday(time),
      1 => strings.slowNextTomorrow(time),
      _ => strings.slowNextOn(formats.weekday(next), time),
    };
  }
}

/// When a scheduled slow mode turns on next, or null when no day is chosen.
///
/// [now] the current time.
/// [from] when it starts, as the time after midnight.
/// [days] the days it starts on, as [DateTime.weekday] numbers.
DateTime? nextSlowStart(DateTime now, Duration from, Set<int> days) {
  for (var offset = 0; offset <= 7; offset++) {
    // Counted in calendar days, as a day with a clock change is longer or
    // shorter than 24 hours.
    final start = DateTime(
      now.year,
      now.month,
      now.day + offset,
      0,
      from.inMinutes,
    );
    if (days.contains(start.weekday) && start.isAfter(now)) return start;
  }
  return null;
}

class _SpeedField extends StatelessWidget {
  const new({
    required this.direction,
    required this.value,
    required this.title,
    required this.onChanged,
  });

  final IconData direction;
  final int value;
  final String title;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final formats = Formats.of(context);
    final measure = formats.speedMeasure(value);
    final text = Theme.of(context).textTheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.line2),
        borderRadius: BorderRadius.circular(Radii.field),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.field),
        onTap: () async {
          final chosen = await editSpeed(context, title: title, value: value);
          if (chosen != null && chosen != value) onChanged(chosen);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            spacing: 8,
            children: [
              Icon(direction, size: 18, color: colors.muted),
              Text(
                measure.value,
                style: text.titleSmall!.copyWith(fontWeight: .w700),
              ),
              Text(
                measure.unit,
                style: text.bodyMedium!.copyWith(color: colors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for a speed in megabytes per second.
///
/// [context] the page's context.
/// [title] what the speed is.
/// [value] the speed now, in bytes per second.
///
/// Returns the new speed in bytes per second, or null when cancelled or
/// left without a speed above zero.
Future<int?> editSpeed(
  BuildContext context, {
  required String title,
  required int value,
}) async {
  final strings = AppLocalizations.of(context);
  final formats = Formats.of(context);
  final controller = TextEditingController(
    text: value > 0 ? formats.exactMegabytes(value) : '',
  );
  final chosen = await showDialog<String>(
    context: context,
    builder: (context) => DialogControllers(
      controllers: [controller],
      child: AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 320,
          child: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
            ],
            decoration: InputDecoration(suffixText: strings.megabytesPerSecond),
            onSubmitted: (text) => Navigator.pop(context, text),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(strings.save),
          ),
        ],
      ),
    ),
  );
  final megabytes = double.tryParse(chosen?.replaceAll(',', '.') ?? '');
  return megabytes == null || megabytes <= 0
      ? null
      : (megabytes * 1000000).round();
}

/// A speed limit that a switch turns on, asking for its value.
class SpeedLimitRow extends StatelessWidget {
  /// Creates the row.
  ///
  /// [icon] the row's icon.
  /// [title] which limit it is.
  /// [limited] whether the limit applies.
  /// [limit] the limit in bytes per second, kept while it is off.
  /// [onLimited] called when the limit is switched on or off.
  /// [onLimit] called with a new limit.
  const new({
    required this.icon,
    required this.title,
    required this.limited,
    required this.limit,
    required this.onLimited,
    required this.onLimit,
    super.key,
  });

  /// The row's icon.
  final Widget icon;

  /// Which limit it is.
  final String title;

  /// Whether the limit applies.
  final bool limited;

  /// The limit in bytes per second.
  final int limit;

  /// Called when the limit is switched on or off.
  final ValueChanged<bool> onLimited;

  /// Called with a new limit.
  final ValueChanged<int> onLimit;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final formats = Formats.of(context);
    Future<void> edit() async {
      final chosen = await editSpeed(context, title: title, value: limit);
      if (chosen == null) return;
      if (chosen != limit) onLimit(chosen);
      if (!limited) onLimited(true);
    }

    // A tap on the row sets the value; the switch alone turns it off.
    return ListTile(
      leading: icon,
      title: Text(title),
      subtitle: Text(limited ? formats.speed(limit) : strings.noLimitValue),
      trailing: Switch(
        value: limited,
        onChanged: (value) => value ? unawaited(edit()) : onLimited(false),
      ),
      onTap: () => unawaited(edit()),
    );
  }
}

class _TimeRange extends StatelessWidget {
  const new({
    required this.from,
    required this.until,
    required this.onFrom,
    required this.onUntil,
  });

  final Duration from;
  final Duration until;
  final ValueChanged<Duration> onFrom;
  final ValueChanged<Duration> onUntil;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final formats = Formats.of(context);
    final text = Theme.of(context).textTheme;
    Future<void> pick(Duration time, ValueChanged<Duration> onPicked) async {
      final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(
          hour: time.inHours % 24,
          minute: time.inMinutes % 60,
        ),
      );
      if (picked != null) {
        onPicked(Duration(hours: picked.hour, minutes: picked.minute));
      }
    }

    return Column(
      crossAxisAlignment: .stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => unawaited(pick(from, onFrom)),
                icon: const Icon(Symbols.schedule_rounded),
                label: Text(strings.timeFrom(formats.timeOfDay(from))),
              ),
            ),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => unawaited(pick(until, onUntil)),
                icon: const Icon(Symbols.schedule_rounded),
                label: Text(strings.timeUntil(formats.timeOfDay(until))),
              ),
            ),
          ],
        ),
        SizedBox(
          height: 14,
          child: CustomPaint(
            painter: _RangePainter(
              from: from,
              until: until,
              track: colors.sunk,
              fill: colors.accent,
            ),
          ),
        ),
        Row(
          children: [
            for (final hour in const [0, 6, 12, 18, 24]) ...[
              if (hour > 0) const Spacer(),
              Text(
                '$hour:00',
                style: text.labelSmall!.copyWith(color: colors.muted),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _DayButtons extends StatelessWidget {
  const new({required this.days, required this.onChanged});

  final Set<int> days;
  final ValueChanged<Set<int>> onChanged;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    return Row(
      spacing: 6,
      children: [
        for (var day = DateTime.monday; day <= DateTime.sunday; day++)
          Expanded(
            child: _DayButton(
              label: _dayName(strings, day),
              selected: days.contains(day),
              colors: colors,
              onTap: () {
                final chosen = {...days};
                if (!chosen.remove(day)) chosen.add(day);
                onChanged(chosen);
              },
            ),
          ),
      ],
    );
  }
}

class _DayButton extends StatelessWidget {
  const new({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final PeercatColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: AnimatedContainer(
      duration: motion(context, Motion.toggle),
      decoration: BoxDecoration(
        color: selected ? colors.accentSoft : colors.surface,
        border: Border.all(color: selected ? colors.accent : colors.line2),
        borderRadius: BorderRadius.circular(Radii.field),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.field),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Center(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelLarge!.copyWith(
                color: selected ? colors.accentText : colors.ink2,
                fontWeight: .w700,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The week ahead with the hours of the slow mode and a line at now.
class _WeekPreview extends StatelessWidget {
  const new({
    required this.from,
    required this.until,
    required this.days,
    required this.now,
  });

  final Duration from;
  final Duration until;
  final Set<int> days;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      spacing: 6,
      children: [
        for (var day = DateTime.monday; day <= DateTime.sunday; day++)
          Row(
            spacing: 10,
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  _dayName(strings, day),
                  style: text.labelSmall!.copyWith(
                    color: day == now.weekday ? colors.ink : colors.muted,
                    fontWeight: day == now.weekday ? .w800 : .w500,
                  ),
                ),
              ),
              Expanded(
                child: SizedBox(
                  height: 10,
                  child: CustomPaint(
                    painter: _RangePainter(
                      from: from,
                      until: until,
                      track: colors.sunk,
                      fill: colors.accent,
                      // The hours past midnight belong to the day before.
                      startsToday: days.contains(day),
                      endsToday:
                          days.contains(day == 1 ? 7 : day - 1) && until < from,
                      now: day == now.weekday ? _sinceMidnight(now) : null,
                      nowColor: colors.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _RangePainter extends CustomPainter {
  const new({
    required this.from,
    required this.until,
    required this.track,
    required this.fill,
    this.startsToday = true,
    this.endsToday = true,
    this.now,
    this.nowColor,
  });

  final Duration from;
  final Duration until;
  final Color track;
  final Color fill;
  final bool startsToday;
  final bool endsToday;
  final Duration? now;
  final Color? nowColor;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    double x(Duration time) =>
        size.width * time.inMinutes / Duration.minutesPerDay;
    void bar(double left, double right, Color color) {
      if (right <= left) return;
      canvas.drawRRect(
        RRect.fromLTRBR(left, 0, right, size.height, radius),
        Paint()..color = color,
      );
    }

    bar(0, size.width, track);
    if (until > from) {
      if (startsToday) bar(x(from), x(until), fill);
    } else {
      if (endsToday) bar(0, x(until), fill);
      if (startsToday) bar(x(from), size.width, fill);
    }
    if (now case final now?) {
      final position = x(now);
      canvas.drawLine(
        Offset(position, -3),
        Offset(position, size.height + 3),
        Paint()
          ..color = nowColor ?? fill
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_RangePainter old) =>
      old.from != from ||
      old.until != until ||
      old.track != track ||
      old.fill != fill ||
      old.startsToday != startsToday ||
      old.endsToday != endsToday ||
      old.now != now;
}

/// How many torrents download and seed at once, and when an idle one gives
/// up its place.
class _Queue extends StatelessWidget {
  const new({required this.settings, required this.set});

  final DaemonSettings settings;
  final _Set set;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final formats = Formats.of(context);
    final o = settings.options;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            StepperRow(
              title: strings.queueDownloads,
              stepper: _OptionalStepper(
                enabled: o.downloadQueueEnabled ?? false,
                value: o.downloadQueueSize ?? 0,
                format: (value) => '$value',
                onChanged: (value) => set(
                  DaemonOptions(
                    downloadQueueEnabled: value > 0,
                    downloadQueueSize: value > 0 ? value : null,
                  ),
                ),
              ),
            ),
            StepperRow(
              title: strings.queueSeeds,
              stepper: _OptionalStepper(
                enabled: o.seedQueueEnabled ?? false,
                value: o.seedQueueSize ?? 0,
                format: (value) => '$value',
                onChanged: (value) => set(
                  DaemonOptions(
                    seedQueueEnabled: value > 0,
                    seedQueueSize: value > 0 ? value : null,
                  ),
                ),
              ),
            ),
            StepperRow(
              title: strings.stalledAfter,
              subtitle: strings.stalledAfterHint,
              stepper: _OptionalStepper(
                enabled: o.stalledQueueEnabled ?? false,
                value: o.stalledAfter?.inMinutes ?? 0,
                step: 5,
                offLabel: strings.never,
                format: (value) => formats.duration(Duration(minutes: value)),
                onChanged: (value) => set(
                  DaemonOptions(
                    stalledQueueEnabled: value > 0,
                    stalledAfter: value > 0 ? Duration(minutes: value) : null,
                  ),
                ),
              ),
            ),
          ],
        ),
        SettingsNote(strings.queueNote),
      ],
    );
  }
}

/// When torrents with the global limits stop seeding.
class _Seeding extends StatelessWidget {
  const new({required this.settings, required this.set});

  final DaemonSettings settings;
  final _Set set;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final formats = Formats.of(context);
    final o = settings.options;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            StepperRow(
              title: strings.stopAtRatio,
              subtitle: strings.stopAtRatioHint,
              stepper: NumberStepper(
                value: o.ratioLimited ?? false ? o.ratioLimit ?? 0 : 0,
                step: 0.25,
                format: (value) => value == 0
                    ? strings.never
                    : formats.ratio(value.toDouble()),
                onChanged: (value) => set(
                  DaemonOptions(
                    ratioLimited: value > 0,
                    ratioLimit: value > 0 ? value.toDouble() : null,
                  ),
                ),
              ),
            ),
            StepperRow(
              title: strings.stopWhenIdle,
              stepper: _OptionalStepper(
                enabled: o.idleLimited ?? false,
                value: o.idleLimit?.inMinutes ?? 0,
                step: 5,
                offLabel: strings.never,
                format: (value) => formats.duration(Duration(minutes: value)),
                onChanged: (value) => set(
                  DaemonOptions(
                    idleLimited: value > 0,
                    idleLimit: value > 0 ? Duration(minutes: value) : null,
                  ),
                ),
              ),
            ),
          ],
        ),
        SettingsNote(strings.seedingNote),
      ],
    );
  }
}

/// A count that a switch of the server turns off, shown as off at 0.
class _OptionalStepper extends StatelessWidget {
  const new({
    required this.enabled,
    required this.value,
    required this.format,
    required this.onChanged,
    this.step = 1,
    this.offLabel,
  });

  final bool enabled;
  final int value;
  final String Function(int value) format;
  // Called with the new count, 0 for off.
  final ValueChanged<int> onChanged;
  final int step;
  final String? offLabel;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return NumberStepper(
      value: enabled ? max(value, 1) : 0,
      step: step,
      format: (value) =>
          value == 0 ? offLabel ?? strings.noLimitValue : format(value.toInt()),
      onChanged: (value) => onChanged(value.toInt()),
    );
  }
}

/// The port with its test, encryption, peer protocols and the peer limits.
class _Network extends ConsumerStatefulWidget {
  const new({required this.id, required this.settings, required this.set});

  final String id;
  final DaemonSettings settings;
  final _Set set;

  @override
  ConsumerState<_Network> createState() => _NetworkState();
}

class _NetworkState extends ConsumerState<_Network> {
  late final TextEditingController _port = TextEditingController(
    text: '${widget.settings.options.peerPort ?? ''}',
  );
  ({PortCheck ipv4, PortCheck ipv6})? _test;
  var _testing = false;

  @override
  void didUpdateWidget(_Network old) {
    super.didUpdateWidget(old);
    final port = '${widget.settings.options.peerPort ?? ''}';
    if (port != '${old.settings.options.peerPort ?? ''}') _port.text = port;
  }

  @override
  void dispose() {
    _port.dispose();
    super.dispose();
  }

  Future<void> _testPort() async {
    final notifier = ref.read(serverSettingsProvider(widget.id).notifier);
    if (notifier.client case final PortTestSource client) {
      await _runTest(client);
    }
  }

  Future<void> _runTest(PortTestSource client) async {
    setState(() {
      _testing = true;
      _test = null;
    });
    Future<PortCheck> test({required bool ipv6}) =>
        client.testPort(ipv6: ipv6).catchError((Object _) => PortCheck.unknown);
    final [ipv4, ipv6] = await Future.wait([
      test(ipv6: false),
      test(ipv6: true),
    ]);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _test = (ipv4: ipv4, ipv6: ipv6);
    });
  }

  void _savePort(String text) {
    final port = int.tryParse(text.trim());
    if (port == null || port < 1 || port > 65535) {
      _port.text = '${widget.settings.options.peerPort ?? ''}';
      return;
    }
    if (port == widget.settings.options.peerPort) return;
    setState(() => _test = null);
    widget.set(DaemonOptions(peerPort: port));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final o = widget.settings.options;
    final set = widget.set;
    final test = _test;
    Widget protocol(
      String name, {
      required bool? value,
      required ValueChanged<bool> onChanged,
    }) => SwitchListTile(
      title: Text(name),
      value: value ?? false,
      onChanged: value == null ? null : onChanged,
    );
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Overline(strings.incomingPort),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: TextField(
                controller: _port,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: PeercatTypography.mono,
                onSubmitted: _savePort,
                onTapOutside: (_) => _savePort(_port.text),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: _testing ? null : () => unawaited(_testPort()),
              icon: _testing
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Symbols.network_check_rounded),
              label: Text(strings.testPort),
            ),
          ],
        ),
        MotionSize(
          duration: Motion.toggle,
          child: test == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: .stretch,
                    spacing: 8,
                    children: [
                      Row(
                        spacing: 10,
                        children: [
                          Expanded(
                            child: _PortResult('IPv4', test.ipv4, colors),
                          ),
                          Expanded(
                            child: _PortResult('IPv6', test.ipv6, colors),
                          ),
                        ],
                      ),
                      if (test.ipv4 == .closed || test.ipv6 == .closed)
                        Text(
                          strings.portClosedHint,
                          style: Theme.of(context).textTheme.bodySmall!
                              .copyWith(color: colors.muted),
                        ),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            SwitchListTile(
              title: Text(strings.randomPort),
              value: o.randomPortOnStart ?? false,
              onChanged: (value) =>
                  set(DaemonOptions(randomPortOnStart: value)),
            ),
            SwitchListTile(
              title: Text(strings.portForwarding),
              subtitle: const Text('UPnP / NAT-PMP'),
              value: o.portForwarding ?? false,
              onChanged: (value) => set(DaemonOptions(portForwarding: value)),
            ),
          ],
        ),
        Overline(strings.encryption),
        ChoiceTiles<Encryption>(
          selected: o.encryption,
          onSelected: (value) => set(DaemonOptions(encryption: value)),
          choices: [
            Choice(
              value: .allowed,
              icon: Symbols.lock_open_rounded,
              title: strings.encryptionAllowed,
              subtitle: strings.encryptionAllowedHint,
            ),
            Choice(
              value: .preferred,
              icon: Symbols.lock_rounded,
              title: strings.encryptionPreferred,
              subtitle: strings.encryptionPreferredHint,
            ),
            Choice(
              value: .required,
              icon: Symbols.enhanced_encryption_rounded,
              title: strings.encryptionRequired,
              subtitle: strings.encryptionRequiredHint,
            ),
          ],
        ),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            Row(
              children: [
                Expanded(
                  child: protocol(
                    'PEX',
                    value: o.peerExchange,
                    onChanged: (v) => set(DaemonOptions(peerExchange: v)),
                  ),
                ),
                Expanded(
                  child: protocol(
                    'DHT',
                    value: o.dht,
                    onChanged: (v) => set(DaemonOptions(dht: v)),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: protocol(
                    'LPD',
                    value: o.localPeerDiscovery,
                    onChanged: (v) => set(DaemonOptions(localPeerDiscovery: v)),
                  ),
                ),
                Expanded(
                  child: protocol(
                    'µTP',
                    value: o.utp,
                    onChanged: (v) => set(DaemonOptions(utp: v)),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            StepperRow(
              icon: Symbols.groups_rounded,
              title: strings.peersInAll,
              stepper: NumberStepper(
                value: o.peerLimit ?? 0,
                format: (value) => '$value',
                step: 10,
                min: 1,
                onChanged: (value) =>
                    set(DaemonOptions(peerLimit: value.toInt())),
              ),
            ),
            StepperRow(
              icon: Symbols.person_rounded,
              title: strings.peersPerTorrent,
              stepper: NumberStepper(
                value: o.peerLimitPerTorrent ?? 0,
                format: (value) => '$value',
                step: 5,
                min: 1,
                onChanged: (value) =>
                    set(DaemonOptions(peerLimitPerTorrent: value.toInt())),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PortResult extends StatelessWidget {
  const new(this.protocol, this.check, this.colors);

  final String protocol;
  final PortCheck check;
  final PeercatColors colors;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final (
      Color background,
      Color foreground,
      IconData icon,
      String label,
    ) = switch (check) {
      .open => (
        colors.goodSoft,
        colors.goodText,
        Symbols.check_circle_rounded,
        strings.portOpen(protocol),
      ),
      .closed => (
        colors.attnSoft,
        colors.attnText,
        Symbols.warning_rounded,
        strings.portClosed(protocol),
      ),
      .unknown => (
        colors.sunk,
        colors.muted,
        Symbols.help_rounded,
        strings.portUnknown(protocol),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(Radii.field),
      ),
      child: Row(
        spacing: 8,
        children: [
          Icon(icon, size: 18, color: foreground, fill: 1),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelLarge!
                  .copyWith(color: foreground, fontWeight: .w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether the blocklist applies, its size, its address and an update on
/// request.
class _Blocklist extends ConsumerStatefulWidget {
  const new({required this.id, required this.settings, required this.set});

  final String id;
  final DaemonSettings settings;
  final _Set set;

  @override
  ConsumerState<_Blocklist> createState() => _BlocklistState();
}

class _BlocklistState extends ConsumerState<_Blocklist> {
  var _updating = false;

  Future<void> _update() async {
    setState(() => _updating = true);
    final updated = await changeSettings(
      context,
      ref,
      widget.id,
      const UpdateBlocklist(),
    );
    if (!mounted) return;
    setState(() => _updating = false);
    if (updated) {
      final strings = AppLocalizations.of(context);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(strings.blocklistUpdated)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final formats = Formats.of(context);
    final settings = widget.settings;
    final o = settings.options;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            SwitchListTile(
              secondary: const Icon(Symbols.block_rounded),
              title: Text(strings.useBlocklist),
              subtitle: Text(
                strings.blocklistEntries(
                  settings.blocklistSize,
                  formats.count(settings.blocklistSize),
                ),
              ),
              value: o.blocklistEnabled ?? false,
              onChanged: (value) =>
                  widget.set(DaemonOptions(blocklistEnabled: value)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              child: Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: PathField(
                      path: o.blocklistUrl ?? '',
                      icon: Symbols.link_rounded,
                      title: strings.blocklistAddress,
                      onChanged: (url) =>
                          widget.set(DaemonOptions(blocklistUrl: url)),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _updating ? null : () => unawaited(_update()),
                    icon: const Icon(Symbols.refresh_rounded),
                    label: Text(strings.updateBlocklist),
                  ),
                ],
              ),
            ),
            MotionSize(
              duration: Motion.toggle,
              child: _updating
                  ? const LinearProgressIndicator()
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
        SettingsNote(strings.blocklistNote),
      ],
    );
  }
}

/// The scripts the daemon runs as torrents are added, finish and stop
/// seeding.
class _Scripts extends StatelessWidget {
  const new({required this.settings, required this.set});

  final DaemonSettings settings;
  final _Set set;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final o = settings.options;
    Widget script({
      required String title,
      required bool? enabled,
      required String? path,
      required DaemonOptions Function({bool? enabled, String? path}) options,
    }) => Padding(
      padding: const EdgeInsets.only(top: Spacing.cardGap),
      child: GroupCard(
        children: [
          Column(
            crossAxisAlignment: .stretch,
            children: [
              SwitchListTile(
                secondary: const Icon(Symbols.terminal_rounded),
                title: Text(title),
                value: enabled ?? false,
                onChanged: (value) => set(options(enabled: value)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Opacity(
                  opacity: enabled ?? false ? 1 : 0.5,
                  child: PathField(
                    path: path ?? '',
                    icon: Symbols.description_rounded,
                    title: title,
                    absolute: true,
                    onChanged: (path) => set(options(path: path)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        if (o.addedScriptEnabled != null)
          script(
            title: strings.scriptAdded,
            enabled: o.addedScriptEnabled,
            path: o.addedScript,
            options: ({enabled, path}) =>
                DaemonOptions(addedScriptEnabled: enabled, addedScript: path),
          ),
        script(
          title: strings.scriptDone,
          enabled: o.doneScriptEnabled,
          path: o.doneScript,
          options: ({enabled, path}) =>
              DaemonOptions(doneScriptEnabled: enabled, doneScript: path),
        ),
        if (o.seedingDoneScriptEnabled != null)
          script(
            title: strings.scriptSeedingDone,
            enabled: o.seedingDoneScriptEnabled,
            path: o.seedingDoneScript,
            options: ({enabled, path}) => DaemonOptions(
              seedingDoneScriptEnabled: enabled,
              seedingDoneScript: path,
            ),
          ),
        SettingsNote(strings.scriptsNote),
      ],
    );
  }
}

/// The trackers the daemon adds to every public torrent.
class _Trackers extends StatefulWidget {
  const new({required this.settings, required this.set});

  final DaemonSettings settings;
  final _Set set;

  @override
  State<_Trackers> createState() => _TrackersState();
}

class _TrackersState extends State<_Trackers> {
  late final TextEditingController _text = TextEditingController(
    text: widget.settings.options.defaultTrackers,
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: Spacing.cardGap),
        TextField(
          controller: _text,
          minLines: 5,
          maxLines: 14,
          keyboardType: TextInputType.multiline,
          style: PeercatTypography.mono.copyWith(fontSize: 13),
          decoration: const InputDecoration(
            hintText:
                'udp://tracker.example.org:6969/announce\n'
                'https://tracker.example.net/announce',
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: ListenableBuilder(
            listenable: _text,
            builder: (context, _) => FilledButton(
              onPressed:
                  _text.text.trim() ==
                      (widget.settings.options.defaultTrackers ?? '').trim()
                  ? null
                  : () => widget.set(
                      DaemonOptions(defaultTrackers: _text.text.trim()),
                    ),
              child: Text(strings.save),
            ),
          ),
        ),
        SettingsNote(strings.defaultTrackersNote),
      ],
    );
  }
}

/// What the daemon tells about itself.
class _Info extends StatelessWidget {
  const new({required this.settings});

  final DaemonSettings settings;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    Widget fact(String label, String value, {bool mono = false}) => ListTile(
      title: Text(label, style: text.bodySmall!.copyWith(color: colors.muted)),
      subtitle: SelectableText(
        value,
        style: mono
            ? PeercatTypography.mono.copyWith(color: colors.ink)
            : text.bodyLarge,
      ),
    );
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            fact(strings.infoVersion, 'Transmission ${settings.version}'),
            fact(
              strings.infoProtocol,
              settings.jsonRpc ? 'JSON-RPC 2.0' : strings.infoLegacyRpc,
            ),
            fact(strings.infoRpcVersion, settings.rpcVersion),
            if (settings.configDir case final folder?)
              fact(strings.infoConfigFolder, folder, mono: true),
          ],
        ),
      ],
    );
  }
}

/// A path or address on the server; a tap edits it.
class PathField extends StatelessWidget {
  /// Creates the field.
  ///
  /// [path] the path now.
  /// [title] what the path is, the title of the editor.
  /// [onChanged] called with a new path.
  /// [icon] the field's icon, a folder by default.
  /// [trailing] shown at the field's end, such as the free space.
  /// [absolute] whether only an absolute path is taken.
  const new({
    required this.path,
    required this.title,
    required this.onChanged,
    this.icon = Symbols.folder_rounded,
    this.trailing,
    this.absolute = false,
    super.key,
  });

  /// The path now.
  final String path;

  /// What the path is.
  final String title;

  /// Called with a new path.
  final ValueChanged<String> onChanged;

  /// The field's icon.
  final IconData icon;

  /// Shown at the field's end.
  final Widget? trailing;

  /// Whether only an absolute path is taken.
  final bool absolute;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.line2),
        borderRadius: BorderRadius.circular(Radii.field),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.field),
        onTap: () async {
          final edited = await _edit(context);
          if (edited != null && edited != path) onChanged(edited);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            spacing: 10,
            children: [
              Icon(icon, size: 20, color: colors.muted),
              Expanded(
                child: Text(
                  path.isEmpty ? '—' : path,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: PeercatTypography.mono.copyWith(
                    color: colors.ink,
                    fontSize: 13.5,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _edit(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final controller = TextEditingController(text: path);
    String? error(String text) =>
        absolute && !_isAbsolute(text.trim()) ? strings.pathNotAbsolute : null;
    return showDialog<String>(
      context: context,
      builder: (context) => DialogControllers(
        controllers: [controller],
        child: StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 460,
              child: TextField(
                controller: controller,
                autofocus: true,
                style: PeercatTypography.mono,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  errorText: controller.text.isEmpty
                      ? null
                      : error(controller.text),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(strings.cancel),
              ),
              FilledButton(
                onPressed: error(controller.text) != null
                    ? null
                    : () => Navigator.pop(context, controller.text.trim()),
                child: Text(strings.save),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // The daemon takes absolute paths only, on Linux or Windows alike.
  static bool _isAbsolute(String path) =>
      path.startsWith('/') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);
}

/// A note under a group of settings.
class SettingsNote extends StatelessWidget {
  /// Creates the note.
  ///
  /// [text] the note.
  const new(this.text, {super.key});

  /// The note.
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
      child: Row(
        crossAxisAlignment: .start,
        spacing: 8,
        children: [
          Icon(Symbols.info_rounded, size: 16, color: colors.muted),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall!
                  .copyWith(color: colors.muted),
            ),
          ),
        ],
      ),
    );
  }
}

String _dayName(AppLocalizations strings, int weekday) => switch (weekday) {
  DateTime.monday => strings.dayMonday,
  DateTime.tuesday => strings.dayTuesday,
  DateTime.wednesday => strings.dayWednesday,
  DateTime.thursday => strings.dayThursday,
  DateTime.friday => strings.dayFriday,
  DateTime.saturday => strings.daySaturday,
  _ => strings.daySunday,
};

// Days in a row join into a range such as "Mo–Fr".
String _dayRanges(AppLocalizations strings, Set<int> days) {
  if (days.length == 7) return strings.everyDay;
  final ranges = <String>[];
  var day = DateTime.monday;
  while (day <= DateTime.sunday) {
    if (!days.contains(day)) {
      day++;
      continue;
    }
    final start = day;
    while (days.contains(day + 1)) {
      day++;
    }
    ranges.add(
      day - start >= 2
          ? '${_dayName(strings, start)}–${_dayName(strings, day)}'
          : [for (var d = start; d <= day; d++) _dayName(strings, d)]
                .join(', '),
    );
    day++;
  }
  return ranges.join(', ').toLowerCase();
}

String _encryptionSummary(AppLocalizations strings, Encryption? encryption) =>
    switch (encryption) {
      .allowed => strings.encryptionAllowedSummary,
      .preferred => strings.encryptionPreferredSummary,
      .required => strings.encryptionRequiredSummary,
      null => '',
    };

int _trackerCount(String trackers) =>
    trackers.split('\n').where((line) => line.trim().isNotEmpty).length;

String _baseName(String path) {
  final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
  return parts.isEmpty ? path : parts.last;
}

Duration _sinceMidnight(DateTime moment) =>
    Duration(hours: moment.hour, minutes: moment.minute);
