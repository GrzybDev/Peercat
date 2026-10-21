import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/dialog_controllers.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/number_stepper.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/app/widgets/turtle_icon.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server_settings.dart';
import 'package:peercat/features/servers/server_settings_page.dart';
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
    ],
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

/// The limits and the slow mode with its own limits.
class _Speed extends ConsumerWidget {
  const new({required this.settings, required this.set});

  final DaemonSettings settings;
  final _Set set;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final o = settings.options;
    final slow = o.slowMode ?? false;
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
                            slow ? strings.slowModeOn : strings.slowModeOff,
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
      ],
    );
  }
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

String _baseName(String path) {
  final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
  return parts.isEmpty ? path : parts.last;
}
